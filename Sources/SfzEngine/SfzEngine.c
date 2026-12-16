#include "SfzEngine.h"
#include <math.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sfizz.h>

#define QSIZE 4096 // 2의 거듭제곱. 150ms 앞만 보내므로 넉넉함
#define BLOCK 512

typedef struct { double frame; int status, d1, d2; } Ev;

struct SfzEngine {
    sfizz_synth_t *synth;      // lock으로 지킴
    os_unfair_lock lock;       // 오디오 스레드는 기다리지 않고 trylock(음원을 바꾸는 순간만 한 블록 쉼)
    _Atomic float gain;
    // 단일 생산자(예약) → 단일 소비자(오디오)
    Ev q[QSIZE];
    _Atomic unsigned head, tail;
    _Atomic unsigned silence_upto; // 정지할 때까지 넣은 사건만 버림(바로 다음 재생의 사건은 살림)
    _Atomic int silence_req;
};

SfzEngine *sfz_create(void) {
    SfzEngine *e = calloc(1, sizeof *e);
    e->lock = OS_UNFAIR_LOCK_INIT;
    atomic_store(&e->gain, 1.0f);
    return e;
}

void sfz_destroy(SfzEngine *e) {
    if (!e) return;
    if (e->synth) sfizz_free(e->synth);
    free(e);
}

static void swap(SfzEngine *e, sfizz_synth_t *s) {
    os_unfair_lock_lock(&e->lock);
    sfizz_synth_t *old = e->synth;
    e->synth = s;
    os_unfair_lock_unlock(&e->lock);
    if (old) sfizz_free(old);
}

bool sfz_load(SfzEngine *e, const char *path, double rate) {
    if (!path) { swap(e, NULL); return true; }
    sfizz_synth_t *s = sfizz_create_synth();
    sfizz_set_sample_rate(s, (float)rate);
    sfizz_set_samples_per_block(s, BLOCK);
    sfizz_set_num_voices(s, 128);
    if (!sfizz_load_file(s, path) || sfizz_get_num_preloaded_samples(s) == 0) { sfizz_free(s); return false; }
    swap(e, s);
    return true;
}

void sfz_set_rate(SfzEngine *e, double rate) {
    os_unfair_lock_lock(&e->lock);
    if (e->synth) sfizz_set_sample_rate(e->synth, (float)rate);
    os_unfair_lock_unlock(&e->lock);
}

void sfz_set_gain(SfzEngine *e, float db) { atomic_store(&e->gain, powf(10, db / 20)); }

void sfz_push(SfzEngine *e, double frame, int status, int d1, int d2) {
    unsigned t = atomic_load_explicit(&e->tail, memory_order_relaxed);
    if (t - atomic_load_explicit(&e->head, memory_order_acquire) >= QSIZE) return;
    e->q[t & (QSIZE - 1)] = (Ev){frame, status, d1, d2};
    atomic_store_explicit(&e->tail, t + 1, memory_order_release);
}

void sfz_silence(SfzEngine *e) {
    atomic_store(&e->silence_upto, atomic_load(&e->tail));
    atomic_store(&e->silence_req, 1);
}

bool sfz_render(SfzEngine *e, double frame, int n, float *left, float *right) {
    memset(left, 0, n * sizeof(float));
    memset(right, 0, n * sizeof(float));
    if (!os_unfair_lock_trylock(&e->lock)) return false;
    sfizz_synth_t *s = e->synth;
    if (!s) {
        atomic_store(&e->head, atomic_load(&e->tail));
        os_unfair_lock_unlock(&e->lock);
        return false;
    }
    if (atomic_exchange(&e->silence_req, 0)) {
        unsigned upto = atomic_load(&e->silence_upto);
        if ((int)(upto - atomic_load(&e->head)) > 0) atomic_store(&e->head, upto);
        for (int k = 0; k < 128; k++) sfizz_send_note_off(s, 0, k, 0);
    }
    float gain = atomic_load_explicit(&e->gain, memory_order_relaxed);
    for (int pos = 0; pos < n; pos += BLOCK) {
        int len = n - pos < BLOCK ? n - pos : BLOCK;
        unsigned h = atomic_load_explicit(&e->head, memory_order_relaxed);
        unsigned t = atomic_load_explicit(&e->tail, memory_order_acquire);
        int last = 0; // sfizz는 한 블록 안 사건을 시각 순으로 받아야 함
        for (; h != t; h++) {
            const Ev *v = &e->q[h & (QSIZE - 1)];
            double at = v->frame - (frame + pos);
            if (at >= len) break;
            int d = at > last ? (int)at : last;
            last = d;
            int kind = v->status & 0xF0;
            if (kind == 0x90 && v->d2 > 0) sfizz_send_note_on(s, d, v->d1, v->d2);
            else if (kind == 0x80 || kind == 0x90) sfizz_send_note_off(s, d, v->d1, v->d2);
            else if (kind == 0xB0) sfizz_send_cc(s, d, v->d1, v->d2);
        }
        atomic_store_explicit(&e->head, h, memory_order_release);
        float *ch[2] = {left + pos, right + pos};
        sfizz_render_block(s, ch, 2, len);
        for (int i = 0; i < len; i++) { left[pos + i] *= gain; right[pos + i] *= gain; }
    }
    os_unfair_lock_unlock(&e->lock);
    return true;
}
