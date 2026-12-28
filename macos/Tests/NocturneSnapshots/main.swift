import Foundation
import NocturneUI

#if DEBUG
let outputPath = CommandLine.arguments.dropFirst().first
    ?? "macos/artifacts/snapshots"
let outputURL = URL(fileURLWithPath: outputPath, isDirectory: true)
MainActor.assumeIsolated {
    do {
        try NocturneSnapshots.renderAll(to: outputURL)
        print("Snapshots written to \(outputURL.path)")
    } catch {
        fputs("Snapshot failed: \(error)\n", stderr)
        exit(1)
    }
}
#else
fputs("Snapshots require a debug build\n", stderr)
exit(1)
#endif
