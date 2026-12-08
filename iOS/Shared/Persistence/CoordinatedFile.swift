import Foundation

enum CoordinatedFile {
    /// All writers use the same coordination URL, including read-modify-write Keychain operations.
    static func write<T>(at url: URL, _ operation: (URL) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { location in
            result = Result { try operation(location) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
}
