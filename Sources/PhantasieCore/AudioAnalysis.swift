import Foundation
import AVFoundation
import Accelerate
import CryptoKit

public struct AudioAnalysis: Codable, Sendable {
    public let duration: Double
    public let sampleRate: Double
    public let channels: Int
    public let seed: UInt32
    public let envelope: [Float]
    public let features: [MusicalFeatures]
    public let hopDuration: Double
    public func features(at time: Double) -> MusicalFeatures {
        guard !features.isEmpty else { return MusicalFeatures() }
        let position = max(0, time / hopDuration)
        let i = min(Int(position), features.count - 1), j = min(i + 1, features.count - 1)
        let f = Float(min(1, position - Double(i)))
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * f }
        let a = features[i], b = features[j]
        return MusicalFeatures(energy: mix(a.energy, b.energy), bass: mix(a.bass, b.bass), mids: mix(a.mids, b.mids),
            treble: mix(a.treble, b.treble), onset: mix(a.onset, b.onset), width: mix(a.width, b.width), motion: mix(a.motion, b.motion))
    }
    public func energy(at time: Double) -> Float {
        guard !envelope.isEmpty else { return 0 }
        let position = max(0, time / hopDuration)
        let i = min(Int(position), envelope.count - 1)
        let j = min(i + 1, envelope.count - 1)
        return envelope[i] + (envelope[j] - envelope[i]) * Float(min(1, position - Double(i)))
    }
}

public enum PhantasieError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

public enum AudioFailure {
    public static func describe(_ error: Error, operation: String, source: URL) -> PhantasieError {
        var lines = ["\(operation) failed for \(source.lastPathComponent)."]
        var current: NSError? = error as NSError
        for _ in 0..<5 {
            guard let failure = current else { break }
            lines.append("\(failure.localizedDescription) [\(failure.domain), code \(failure.code)]")
            if let reason = failure.localizedFailureReason { lines.append(reason) }
            current = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .message(lines.joined(separator: "\n"))
    }
}

public enum AudioAnalyzer {
    public static func analyze(_ url: URL) throws -> AudioAnalysis {
        let file: AVAudioFile
        do {
            // Analysis always indexes planar Float32 PCM, irrespective of the source encoding.
            file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch { throw AudioFailure.describe(error, operation: "Opening audio", source: url) }
        let format = file.processingFormat
        guard file.length > 0, format.sampleRate > 0, format.channelCount <= 2,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2048) else {
            throw PhantasieError.message("Choose a nonempty mono or stereo audio recording.")
        }
        var values: [Float] = []
        var features: [MusicalFeatures] = []
        let size = 2048
        guard let fft = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD) else {
            throw PhantasieError.message("Could not create frequency analysis.")
        }
        defer { vDSP_DFT_DestroySetup(fft) }
        var window = [Float](repeating: 0, count: size)
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        var previousSpectrum = [Float](repeating: 0, count: size / 2)
        var motion: Float = 0

        var hash = SHA256()
        var total: Int64 = 0
        while file.framePosition < file.length {
            try Task.checkCancellation()
            do { try file.read(into: buffer, frameCount: buffer.frameCapacity) }
            catch { throw AudioFailure.describe(error, operation: "Decoding audio at \(String(format: "%.2f", Double(total) / format.sampleRate)) seconds", source: url) }
            let count = Int(buffer.frameLength)
            guard count > 0, let channels = buffer.floatChannelData else { break }
            var mono = [Float](repeating: 0, count: count)
            for channel in 0..<Int(format.channelCount) {
                for index in 0..<count { mono[index] += channels[channel][index] / Float(format.channelCount) }
            }
            var rms: Float = 0
            vDSP_rmsqv(mono, 1, &rms, vDSP_Length(count))
            values.append(rms.isFinite ? rms : 0)
            var real = [Float](repeating: 0, count: size)
            let imaginary = [Float](repeating: 0, count: size)
            var outReal = real, outImaginary = real
            // Average channel power rather than summing waveforms: antiphase stereo must not disappear.
            var spectrum = [Float](repeating: 0, count: size / 2)
            var totalPower: Float = 0, sidePower: Float = 0
            for channel in 0..<Int(format.channelCount) {
                for index in 0..<count {
                    let sample = channels[channel][index]
                    real[index] = sample.isFinite ? sample * window[index] : 0
                    totalPower += sample.isFinite ? sample * sample : 0
                }
                vDSP_DFT_Execute(fft, real, imaginary, &outReal, &outImaginary)
                for bin in 1..<size / 2 {
                    spectrum[bin] += (outReal[bin] * outReal[bin] + outImaginary[bin] * outImaginary[bin]) / Float(format.channelCount)
                }
            }
            if format.channelCount == 2 {
                for index in 0..<count {
                    let side = (channels[0][index] - channels[1][index]) * 0.5
                    if side.isFinite { sidePower += side * side }
                }
            }
            var bands = SIMD3<Float>(repeating: 0)
            var flux: Float = 0
            for bin in 1..<size / 2 {
                let hz = Double(bin) * format.sampleRate / Double(size)
                let band = hz < 250 ? 0 : (hz < 2500 ? 1 : 2)
                bands[band] += spectrum[bin]
                flux += max(0, sqrt(spectrum[bin]) - sqrt(previousSpectrum[bin]))
            }
            previousSpectrum = spectrum
            let energy = sqrt(totalPower / Float(max(1, count * Int(format.channelCount))))
            features.append(MusicalFeatures(energy: energy, bass: sqrt(bands.x) / Float(size),
                mids: sqrt(bands.y) / Float(size), treble: sqrt(bands.z) / Float(size), onset: flux / Float(size),
                width: totalPower > 0 ? min(1, sqrt(2 * sidePower / totalPower)) : 0))

            mono.withUnsafeBytes { hash.update(bufferPointer: $0) }
            total += Int64(count)
        }
        guard total > 0 else { throw PhantasieError.message("The file contains no decodable audio.") }
        let digest = hash.finalize()
        let seed = digest.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        // One shared spectral reference preserves bass/mid/treble balance. A noise floor prevents silence amplification.
        let reference = max(0.0001, features.map { max($0.bass, max($0.mids, $0.treble)) }.max() ?? 0)
        let energyPeak = max(0.0001, features.map(\.energy).max() ?? 0)
        let onsetPeak = max(0.0001, features.map(\.onset).max() ?? 0)
        var previous = MusicalFeatures()
        for index in features.indices {
            var current = features[index]
            current.energy = min(1, current.energy / energyPeak)
            current.bass = min(1, current.bass / reference)
            current.mids = min(1, current.mids / reference)
            current.treble = min(1, current.treble / reference)
            current.onset = min(1, current.onset / onsetPeak)
            // Fast attack and slower release; no abrupt full-screen flashes.
            func smooth(_ value: Float, _ old: Float) -> Float { old + (value - old) * (value > old ? 0.8 : 0.22) }
            current.bass = smooth(current.bass, previous.bass)
            current.mids = smooth(current.mids, previous.mids)
            current.treble = smooth(current.treble, previous.treble)
            current.onset = max(current.onset, previous.onset * 0.65)
            motion += (0.12 + current.energy * 0.7 + current.onset * 0.4) * Float(2048 / format.sampleRate)
            current.motion = motion
            features[index] = current
            previous = current
        }
        let peak = values.max() ?? 0
        // The analytical copy is normalized; soundtrack samples are never changed.
        let normalized = values.map { peak > 0 ? sqrt($0 / peak) : 0 }
        return AudioAnalysis(duration: Double(total) / format.sampleRate, sampleRate: format.sampleRate,
                             channels: Int(format.channelCount), seed: seed, envelope: normalized, features: features,
                             hopDuration: 2048 / format.sampleRate)
    }
}
