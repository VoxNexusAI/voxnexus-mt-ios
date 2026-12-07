import AVFoundation
import VoxNexusMTCore

/// The microphone through AVAudioEngine. The input tap's buffers are converted to 16 kHz mono floats (one stateful
/// converter, so its filter runs on across buffers) and kept until the speech queue reads them. RootView checks the
/// permission before a hold starts; the audio stays in memory and goes to the recognizer only.
final class MicSource: AudioSource, @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(speechSampleRate),
                                       channels: 1, interleaved: false)!
    private let condition = NSCondition()
    private var samples: [Float] = []
    private var readAt = 0
    private var closed = false
    private var tapped = false

    func open() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
        } catch {
            throw MicError("audio session: \(error.localizedDescription)")
        }
        #endif
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: format)
        else { throw MicError("no microphone input") }
        self.converter = converter
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.append(buffer)
        }
        tapped = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            close()
            throw MicError("cannot start recording: \(error.localizedDescription)")
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = format.sampleRate / buffer.format.sampleRate
        guard let out = AVAudioPCMBuffer(pcmFormat: format,
                                         frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
        else { return }
        var given = false
        var error: NSError?
        // "no data now" rather than "end of stream": the converter keeps its state for the next buffer
        converter.convert(to: out, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = out.floatChannelData, out.frameLength > 0 else { return }
        condition.lock()
        samples.append(contentsOf: UnsafeBufferPointer(start: channel[0], count: Int(out.frameLength)))
        condition.broadcast()
        condition.unlock()
    }

    func read(into buffer: inout [Float]) throws -> Int {
        condition.lock()
        defer { condition.unlock() }
        // half a second without audio (an interruption, a call) gives back what there is, so the hold can end
        while samples.count - readAt < buffer.count && !closed {
            if !condition.wait(until: Date().addingTimeInterval(0.5)) { break }
        }
        let n = min(buffer.count, samples.count - readAt)
        if n == 0 { return closed ? -1 : 0 }
        for i in 0..<n { buffer[i] = samples[readAt + i] }
        readAt += n
        if readAt >= 1 << 16 {
            samples.removeFirst(readAt)
            readAt = 0
        }
        return n
    }

    func close() {
        condition.lock()
        let wasClosed = closed
        closed = true
        condition.broadcast()
        condition.unlock()
        guard !wasClosed else { return }
        if tapped { engine.inputNode.removeTap(onBus: 0) }
        engine.stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
