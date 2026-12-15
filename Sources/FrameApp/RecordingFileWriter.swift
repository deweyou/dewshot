import Foundation
import FrameCore

final class RecordingFileWriter {
    private let fileManager: FileManager
    private let naming: RecordingNaming
    private let saveDirectory: () throws -> URL

    init(
        fileManager: FileManager = .default,
        naming: RecordingNaming = RecordingNaming(),
        saveDirectory: @escaping () throws -> URL = { try SettingsStore.screenshotDirectory() }
    ) {
        self.fileManager = fileManager
        self.naming = naming
        self.saveDirectory = saveDirectory
    }

    func copyRecording(
        from sourceURL: URL,
        format: RecordingFormat,
        date: Date = Date(),
        directory: URL? = nil
    ) throws -> URL {
        let directory = try directory ?? saveDirectory()
        let destination = directory.appendingPathComponent(
            naming.filename(for: date, format: format),
            isDirectory: false
        )

        var candidate = destination
        var suffix = 2
        while true {
            do {
                try fileManager.copyItem(at: sourceURL, to: candidate)
                return candidate
            } catch CocoaError.fileWriteFileExists {
                let stem = destination.deletingPathExtension().lastPathComponent
                candidate = directory.appendingPathComponent("\(stem) \(suffix).\(format.fileExtension)")
                suffix += 1
            }
        }
    }
}
