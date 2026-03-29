import Foundation

struct RcloneUploadResult {
    let remotePath: String
}

final class RcloneUploadService {
    private let validator: RcloneConfigValidator

    init(validator: RcloneConfigValidator) {
        self.validator = validator
    }

    func upload(fileURL: URL, executablePath: String, configPath: String, remotePath: String) async throws -> RcloneUploadResult {
        let validated = try validator.validate(
            executablePath: executablePath,
            configPath: configPath,
            remotePath: remotePath
        )

        let destination = validated.remotePath + "/" + fileURL.lastPathComponent
        try await runRclone(
            executableURL: validated.executableURL,
            configURL: validated.configURL,
            sourceURL: fileURL,
            destination: destination
        )

        return RcloneUploadResult(remotePath: destination)
    }

    private func runRclone(executableURL: URL, configURL: URL, sourceURL: URL, destination: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = [
                "copyto",
                sourceURL.path,
                destination,
                "--config",
                configURL.path
            ]

            let stderrPipe = Pipe()
            let stdoutPipe = Pipe()
            process.standardError = stderrPipe
            process.standardOutput = stdoutPipe

            process.terminationHandler = { process in
                let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()

                if process.terminationStatus == 0 {
                    continuation.resume()
                    return
                }

                let stderrMessage = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let stdoutMessage = String(data: stdoutData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let message = [stderrMessage, stdoutMessage]
                    .compactMap { $0 }
                    .first(where: { !$0.isEmpty }) ?? "rclone upload failed"
                continuation.resume(throwing: RcloneUploadError.executionFailed(message))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

enum RcloneUploadError: LocalizedError {
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .executionFailed(let message):
            return message
        }
    }
}
