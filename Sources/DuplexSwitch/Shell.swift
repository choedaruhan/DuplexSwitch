import Foundation

struct CommandResult: Sendable {
    let status: Int32
    let stdout: String
    let stderr: String
    let timedOut: Bool

    var succeeded: Bool { status == 0 && !timedOut }

    var errorMessage: String {
        if timedOut { return "프린터 응답이 없습니다 (시간 초과)" }
        return stderr.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Shell {
    /// Blocking helper. Slow PPD queries run off the main thread; the fast ones
    /// (lpstat, lpoptions -p) are fine inline. A watchdog keeps an offline printer
    /// from blocking for 15+ seconds.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 8) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments

        // Keep lpstat/lpoptions messages in English so parsing stays predictable.
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return CommandResult(status: -1, stdout: "", stderr: error.localizedDescription, timedOut: false)
        }

        let watchdog = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer { watchdog.cancel() }

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        return CommandResult(
            status: process.terminationStatus,
            stdout: String(decoding: stdoutData, as: UTF8.self),
            stderr: String(decoding: stderrData, as: UTF8.self),
            timedOut: process.terminationReason == .uncaughtSignal
        )
    }
}
