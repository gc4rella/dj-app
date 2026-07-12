import Foundation

@main
enum GenerateDemoLoops {
    static func main() throws {
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/Resources/DemoLoops", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        for style in DemoLoopGenerator.ClubStyle.allCases {
            let url = output.appendingPathComponent(style.fileName).appendingPathExtension("wav")
            try DemoLoopGenerator.writeClubLoop(to: url, style: style)
            print("Generated \(url.lastPathComponent)")
        }
    }
}
