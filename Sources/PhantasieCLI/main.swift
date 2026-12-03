import Foundation
import PhantasieCore

@main struct CLI {
    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard args.count >= 2 else {
                print("Usage: phantasie render INPUT OUTPUT [--smoke] [--portrait] [--preview] [--title TITLE] [--artist ARTIST] [--album ALBUM] [--label LABEL] [--year YEAR] [--originally-by ARTIST] [--cover PATH] [--link URL] [--fade]\n       phantasie direct INPUT\n       phantasie understand INPUT\n       phantasie analyze INPUT\n       phantasie validate OUTPUT")
                return
            }
            let url = URL(fileURLWithPath: args[1])
            switch args[0] {
            case "direct":
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-direction-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                let readable = try await AudioSourcePreparer.prepare(url, in: folder)
                let analysis = try AudioAnalyzer.analyze(readable)
                let native = try? await MusicalScore.analyze(readable)
                try printJSON(ArtDirector.plan(analysis: analysis, nativeBoundaries: native?.sectionBoundaries))
            case "understand":
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("phantasie-understand-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                try await printJSON(MusicalScore.analyze(AudioSourcePreparer.prepare(url, in: folder)).result)
            case "analyze": try printJSON(AudioAnalyzer.analyze(url))
            case "validate": try await printJSON(ExportValidator.validate(url))
            case "render":
                guard args.count >= 3 else { throw PhantasieError.message("Provide an output MP4 path.") }
                var credits = (try? await MetadataReader.read(url)) ?? SongCredits()
                // Embedded album art is used like the app's pre-fill; --cover replaces it. Nothing is written back to the recording.
                var cover = try? await MetadataReader.readCover(url)
                var index = 3
                while index < args.count {
                    let flag = args[index]
                    if flag == "--smoke" || flag == "--portrait" || flag == "--preview" || flag == "--fade" { index += 1; continue }
                    guard ["--title", "--artist", "--album", "--label", "--year", "--originally-by", "--cover", "--link"].contains(flag), index + 1 < args.count else {
                        throw PhantasieError.message("Unknown or incomplete option: \(flag)")
                    }
                    let value = args[index + 1]
                    switch flag { case "--title": credits.title = value; case "--artist": credits.artist = value
                    case "--album": credits.album = value; case "--label": credits.recordLabel = value; case "--year": credits.year = value
                    case "--cover": cover = try CoverArt(url: URL(fileURLWithPath: value))
                    case "--link": credits.link = value
                    default: credits.originallyBy = value }
                    index += 2
                }
                guard credits.isValid else { throw PhantasieError.message("No embedded song title. Supply --title \"Song title\".") }
                _ = try QRLink.payload(from: credits.link)
                try await VideoExporter.export(source: url, destination: URL(fileURLWithPath: args[2]), profile: args.contains("--smoke")
                    ? (args.contains("--portrait") ? ExportProfile(width: 360, height: 640, fps: 60) : .smoke)
                    : args.contains("--preview")
                    ? (args.contains("--portrait") ? VideoOrientation.portrait : .landscape).profile(quality: .preview)
                    : (args.contains("--portrait") ? .portrait : .youtube), credits: credits.cleaned, cover: cover,
                    labelTiming: args.contains("--fade") ? .fade : .on) { value in
                    if Int(value.fraction * 100) % 10 == 0 { print("\(value.stage): \(Int(value.fraction * 100))%") }
                }
                print("Created \(args[2])")
            default: throw PhantasieError.message("Unknown command: \(args[0])")
            }
        } catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
    }
    static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }
}
