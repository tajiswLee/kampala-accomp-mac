#if os(macOS)
import AVFoundation
import SfzEngine

/// sfz 음원으로 치는 피아노. AVAudioUnitSampler는 sfz와 1GB 넘는 음원을 못 읽어 sfizz로 소리를 만든다.
/// 큰 음원은 앞부분만 메모리에 두고 나머지는 치는 동안 디스크에서 읽는다.
@MainActor
final class SfzPiano {
    let node: AVAudioSourceNode
    private(set) var isLoaded = false
    private var loadedURL: URL?
    private let box: EngineBox

    /// 출력 샘플레이트. 예약 시각(샘플)과 같은 눈금이어야 함
    var rate: Double = 48000 { didSet { if rate != oldValue { sfz_set_rate(box.engine, rate) } } }

    init() {
        box = EngineBox()
        node = makeSfzNode(box)
    }

    /// nil이면 비운다. 소리 낼 준비가 되면 true
    func load(_ url: URL?, gain: Float) -> Bool {
        if url != loadedURL || url == nil {
            isLoaded = sfz_load(box.engine, url?.path, rate) && url != nil
            if !isLoaded { _ = sfz_load(box.engine, nil, rate) }
            loadedURL = isLoaded ? url : nil
        }
        sfz_set_gain(box.engine, gain)
        return isLoaded
    }

    func send(at sample: Double, _ bytes: [UInt8]) {
        sfz_push(box.engine, sample, Int32(bytes[0]), Int32(bytes[1]), Int32(bytes[2]))
    }

    func silence() { sfz_silence(box.engine) }
}

/// 오디오 스레드와 나눠 갖는 엔진. 노드가 놓을 때까지 살아 있음
private final class EngineBox: @unchecked Sendable {
    let engine: OpaquePointer = sfz_create()
    deinit { sfz_destroy(engine) }
}

// MainActor 안에서 만든 클로저는 오디오 스레드에서 불리면 Swift 6 격리 검사로 멈추므로 밖에서 만든다
private func makeSfzNode(_ box: EngineBox) -> AVAudioSourceNode {
    AVAudioSourceNode { isSilence, time, frames, output in
        let out = UnsafeMutableAudioBufferListPointer(output)
        guard out.count == 2, let l = out[0].mData, let r = out[1].mData else { return kAudioUnitErr_FormatNotSupported }
        let sounding = sfz_render(box.engine, time.pointee.mSampleTime, Int32(frames),
                                  l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self))
        if !sounding { isSilence.pointee = true }
        return noErr
    }
}
#endif
