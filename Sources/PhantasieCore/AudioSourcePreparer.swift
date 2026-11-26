import Foundation
import AVFoundation

/// Makes container variants readable by AVAudioFile without changing the original file.
public enum AudioSourcePreparer {
    public static func prepare(_ source: URL, in directory: URL) async throws -> URL {
        do {
            _ = try AVAudioFile(forReading: source, commonFormat: .pcmFormatFloat32, interleaved: false)
            return source
        } catch {
            try Task.checkCancellation()
            // AVAsset can handle fragmented MP4 and some container/extension mismatches
            // that AudioFile cannot open. Flatten into M4A without reencoding the audio.
            var assetSource = source
            let handle = try FileHandle(forReadingFrom: source)
            let header = try handle.read(upToCount: 12) ?? Data()
            try handle.close()
            if header.count >= 8, String(data: header.subdata(in: 4..<8), encoding: .ascii) == "ftyp" {
                // AVFoundation also uses filename hints. Correct the hint on a private copy.
                let containerCopy = directory.appendingPathComponent("container-source.m4a")
                try FileManager.default.copyItem(at: source, to: containerCopy)
                assetSource = containerCopy
                if (try? AVAudioFile(forReading: containerCopy, commonFormat: .pcmFormatFloat32, interleaved: false)) != nil {
                    return containerCopy
                }
            }
            let normalized = directory.appendingPathComponent("readable-source.m4a")
            guard let session = AVAssetExportSession(asset: AVURLAsset(url: assetSource), presetName: AVAssetExportPresetPassthrough) else {
                throw AudioFailure.describe(error, operation: "Opening audio", source: source)
            }
            do {
                try await session.export(to: normalized, as: .m4a)
                _ = try AVAudioFile(forReading: normalized, commonFormat: .pcmFormatFloat32, interleaved: false)
                try Task.checkCancellation()
                return normalized
            } catch is CancellationError { throw CancellationError() }
            catch { throw AudioFailure.describe(error, operation: "Preparing audio container", source: source) }
        }
    }
}
