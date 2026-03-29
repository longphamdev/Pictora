import Foundation

struct RcloneValidationResult {
    let executableURL: URL
    let configURL: URL
    let remotePath: String
}

final class RcloneConfigValidator {
    func isExecutableAvailable(at executablePath: String) -> Bool {
        let trimmedExecutablePath = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExecutablePath.isEmpty else {
            return false
        }

        return FileManager.default.isExecutableFile(atPath: trimmedExecutablePath)
    }

    func validate(executablePath: String, configPath: String, remotePath: String) throws -> RcloneValidationResult {
        let fileManager = FileManager.default
        let trimmedExecutablePath = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedConfigPath = configPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRemotePath = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)

        let executableURL = URL(fileURLWithPath: trimmedExecutablePath)
        let configURL = URL(fileURLWithPath: trimmedConfigPath)

        guard !trimmedRemotePath.isEmpty else {
            throw RcloneValidationError.emptyRemotePath
        }
        guard trimmedRemotePath.contains(":") else {
            throw RcloneValidationError.invalidRemotePath
        }
        guard fileManager.isExecutableFile(atPath: executableURL.path) else {
            throw RcloneValidationError.invalidExecutable
        }
        guard fileManager.fileExists(atPath: configURL.path) else {
            throw RcloneValidationError.missingConfig
        }

        return RcloneValidationResult(
            executableURL: executableURL,
            configURL: configURL,
            remotePath: trimmedRemotePath
        )
    }
}

enum RcloneValidationError: LocalizedError {
    case invalidExecutable
    case missingConfig
    case emptyRemotePath
    case invalidRemotePath

    var errorDescription: String? {
        switch self {
        case .invalidExecutable:
            return "The rclone executable path is invalid or not executable."
        case .missingConfig:
            return "The rclone config file could not be found."
        case .emptyRemotePath:
            return "The rclone remote path is required."
        case .invalidRemotePath:
            return "The rclone remote path must include a remote name, for example remote:folder."
        }
    }
}
