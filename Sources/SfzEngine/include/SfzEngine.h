// sfz 피아노 한 대(sfizz). 예약 스레드가 샘플 시각과 함께 넣은 건반 사건을 오디오 스레드가 그 샘플에서 친다.
#pragma once
#include <stdbool.h>

typedef struct SfzEngine SfzEngine;

SfzEngine *sfz_create(void);
void sfz_destroy(SfzEngine *e); // 렌더가 끝난 뒤에만

// 제어 스레드(한 곳에서만)
bool sfz_load(SfzEngine *e, const char *path, double rate); // path가 NULL이면 비움(메모리 돌려줌). 읽는 동안 이전 소리는 그대로
void sfz_set_rate(SfzEngine *e, double rate);
void sfz_set_gain(SfzEngine *e, float db);
void sfz_push(SfzEngine *e, double frame, int status, int d1, int d2);
void sfz_silence(SfzEngine *e); // 예약된 사건을 버리고 울리는 음을 뗌

// 오디오 스레드. [frame, frame + n)을 left·right에 씀. 낼 소리가 있으면 true
bool sfz_render(SfzEngine *e, double frame, int n, float *left, float *right);
