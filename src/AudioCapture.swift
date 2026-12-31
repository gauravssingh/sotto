import Foundation
import AVFoundation
import CoreAudio

struct AudioInputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum AudioLoadError: LocalizedError {
    case formatCreationFailed
    case converterCreationFailed
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .formatCreationFailed: return "Failed to create 16 kHz mono Float32 audio format."
        case .converterCreationFailed: return "Failed to create audio format converter."
        case .conversionFailed(let msg): return "Audio conversion failed: \(msg)"
        }
    }
}

final class AudioCapture {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let targetFormat: AVAudioFormat
    private var isRunning = false

    var selectedDeviceUID: String? // nil = system default
    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?

    init() {
        self.targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        )!
    }

    static func listInputDevices() -> [AudioInputDevice] {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }

        var result: [AudioInputDevice] = []
        for id in deviceIDs {
            // Check input stream count
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else {
                continue
            }

            // UID
            var uidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var uidRef: CFString?
            var uidSize = UInt32(MemoryLayout<CFString?>.size)
            let uidOK = withUnsafeMutablePointer(to: &uidRef) {
                AudioObjectGetPropertyData(id, &uidAddr, 0, nil, &uidSize, $0)
            }
            guard uidOK == noErr, let uid = uidRef as String? else { continue }

            // Name
            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var nameRef: CFString?
            var nameSize = UInt32(MemoryLayout<CFString?>.size)
            let nameOK = withUnsafeMutablePointer(to: &nameRef) {
                AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, $0)
            }
            let name = (nameOK == noErr ? (nameRef as String?) : nil) ?? "Input Device \(id)"
            result.append(AudioInputDevice(id: id, uid: uid, name: name))
        }
        return result
    }

    private func applySelectedDeviceIfNeeded(to inputNode: AVAudioInputNode) {
        guard let uid = selectedDeviceUID,
              !uid.isEmpty,
              let device = Self.listInputDevices().first(where: { $0.uid == uid }),
              let audioUnit = inputNode.audioUnit else {
            return
        }
        var deviceID = device.id
        AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
    }

    func start() throws {
        guard !isRunning else { return }
        let inputNode = engine.inputNode
        applySelectedDeviceIfNeeded(to: inputNode)

        // Always read inputFormat first; after engine.reset() or when no mic is selected,
        // outputFormat(forBus: 0) can report 0 Hz / 0 channels, causing installTap to throw NSException (SIGABRT).
        let hwFormat = inputNode.inputFormat(forBus: 0)
        let outFormat = inputNode.outputFormat(forBus: 0)
        let tapFormat: AVAudioFormat
        if outFormat.sampleRate > 0 && outFormat.channelCount > 0 {
            tapFormat = outFormat
        } else if hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 {
            tapFormat = hwFormat
        } else {
            throw AudioLoadError.conversionFailed("No active microphone input detected. Connect a microphone or check System Settings → Sound → Input.")
        }

        guard let converter = AVAudioConverter(from: tapFormat, to: targetFormat) else {
            throw AudioLoadError.converterCreationFailed
        }
        self.converter = converter

        // Ensure no stale tap remains before installing a new one
        inputNode.removeTap(onBus: 0)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let ratio = self.targetFormat.sampleRate / max(1, tapFormat.sampleRate)
            let outFrames = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 16)
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: self.targetFormat, frameCapacity: outFrames) else {
                return
            }

            var provided = false
            var convError: NSError?
            let status = converter.convert(to: outBuf, error: &convError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return buffer
            }

            if status == .error || convError != nil {
                return
            }
            let count = Int(outBuf.frameLength)
            guard count > 0, let channelData = outBuf.floatChannelData?[0] else { return }

            var samples = [Float](repeating: 0, count: count)
            var sumSq: Float = 0
            for i in 0..<count {
                let s = max(-1.0, min(1.0, channelData[i]))
                samples[i] = s
                sumSq += s * s
            }
            let rms = sqrt(sumSq / Float(count))
            let normalized = min(1.0, rms * 6.0)
            self.onLevel?(normalized)
            self.onSamples?(samples)
        }

        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
        isRunning = false
        onLevel?(0)
    }

    static func loadPCM16k(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let inputFormat = file.processingFormat
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioLoadError.formatCreationFailed
        }

        if inputFormat.sampleRate == 16000 && inputFormat.channelCount == 1 && inputFormat.commonFormat == .pcmFormatFloat32 {
            let frames = AVAudioFrameCount(file.length)
            guard let buf = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frames) else {
                throw AudioLoadError.conversionFailed("Unable to allocate buffer")
            }
            try file.read(into: buf)
            let count = Int(buf.frameLength)
            guard let ptr = buf.floatChannelData?[0] else { return [] }
            return Array(UnsafeBufferPointer(start: ptr, count: count))
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioLoadError.converterCreationFailed
        }

        let inChunkFrames: AVAudioFrameCount = 16384
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inChunkFrames) else {
            throw AudioLoadError.conversionFailed("Unable to allocate input buffer")
        }

        let ratio = targetFormat.sampleRate / inputFormat.sampleRate
        let outCap = AVAudioFrameCount(Double(inChunkFrames) * ratio + 64)
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else {
            throw AudioLoadError.conversionFailed("Unable to allocate output buffer")
        }

        var result: [Float] = []
        result.reserveCapacity(Int(Double(file.length) * ratio) + 64)

        var done = false
        while !done {
            outBuf.frameLength = 0
            var readErr: Error?
            var convErr: NSError?

            let status = converter.convert(to: outBuf, error: &convErr) { _, outStatus in
                do {
                    let remaining = file.length - file.framePosition
                    if remaining <= 0 {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    let toRead = min(inChunkFrames, AVAudioFrameCount(remaining))
                    inBuf.frameLength = 0
                    try file.read(into: inBuf, frameCount: toRead)
                    if inBuf.frameLength == 0 {
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuf
                } catch {
                    readErr = error
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }

            if let readErr {
                throw readErr
            }
            if let convErr {
                throw AudioLoadError.conversionFailed(convErr.localizedDescription)
            }
            if outBuf.frameLength > 0, let ptr = outBuf.floatChannelData?[0] {
                let count = Int(outBuf.frameLength)
                result.append(contentsOf: UnsafeBufferPointer(start: ptr, count: count))
            }
            if status == .endOfStream || status == .error {
                done = true
            }
        }

        return result
    }
}
