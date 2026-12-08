import Foundation

struct WatchSnapshotFileStore: Sendable {
    let fileURL: URL

    func load() throws -> WatchUsageSnapshotEnvelope? {
        try read(at: fileURL)
    }

    private func read(at url: URL) throws -> WatchUsageSnapshotEnvelope? {
        do {
            return try WatchUsageSnapshotCodec.decode(Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    @discardableResult
    func save(_ envelope: WatchUsageSnapshotEnvelope, partial: Bool = false) throws -> WatchUsageSnapshotEnvelope {
        try CoordinatedFile.write(at: fileURL) { url in
            let merged = try read(at: url)?.merging(envelope, partial: partial) ?? envelope
            try WatchUsageSnapshotCodec.encode(merged).write(to: url, options: .atomic)
            return merged
        }
    }
}
