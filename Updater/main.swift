import Foundation
import Dispatch

let arguments = CommandLine.arguments
let auto = arguments.contains("--auto")
guard auto || arguments.contains("--check") else {
    FileHandle.standardError.write(Data("Usage: stremio-autoplay-updater --auto|--check\n".utf8))
    exit(64)
}

Task {
    let code = await UpdaterService.runBackground(auto: auto)
    exit(code)
}
dispatchMain()
