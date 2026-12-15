import AppKit
import Foundation
import FrameCore

enum CaptureHistoryKind: String, Codable, CaseIterable, Equatable {
    case screenshot
    case recording
}

enum CaptureHistoryRetention: String, CaseIterable, Identifiable {
    case oneDay
    case sevenDays
    case thirtyDays
    case forever

    var id: String {
        rawValue
    }

    var duration: TimeInterval? {
        switch self {
        case .oneDay:
            24 * 60 * 60
        case .sevenDays:
            7 * 24 * 60 * 60
        case .thirtyDays:
            30 * 24 * 60 * 60
        case .forever:
            nil
        }
    }
}

enum CaptureHistorySizeLimit: Hashable, Identifiable {
    case fiveHundredMB
    case twoGB
    case fiveGB
    case custom(bytes: Int)

    init?(rawValue: String) {
        switch rawValue {
        case Self.fiveHundredMB.rawValue:
            self = .fiveHundredMB
        case Self.twoGB.rawValue:
            self = .twoGB
        case Self.fiveGB.rawValue:
            self = .fiveGB
        default:
            return nil
        }
    }

    var id: String {
        rawValue
    }

    var rawValue: String {
        switch self {
        case .fiveHundredMB:
            "500MB"
        case .twoGB:
            "2GB"
        case .fiveGB:
            "5GB"
        case let .custom(bytes):
            "custom-\(bytes)"
        }
    }

    var bytes: Int {
        switch self {
        case .fiveHundredMB:
            500 * 1024 * 1024
        case .twoGB:
            2 * 1024 * 1024 * 1024
        case .fiveGB:
            5 * 1024 * 1024 * 1024
        case let .custom(bytes):
            max(bytes, 0)
        }
    }

    static let settingsCases: [CaptureHistorySizeLimit] = [.fiveHundredMB, .twoGB, .fiveGB]
}

extension CaptureHistoryRetention {
    func displayName(strings: AppStrings) -> String {
        switch (strings.language, self) {
        case (.zhHans, .oneDay):
            "1 天"
        case (.en, .oneDay):
            "1 day"
        case (.zhHans, .sevenDays):
            "7 天"
        case (.en, .sevenDays):
            "7 days"
        case (.zhHans, .thirtyDays):
            "30 天"
        case (.en, .thirtyDays):
            "30 days"
        case (.zhHans, .forever):
            "永不自动删除"
        case (.en, .forever):
            "Never"
        }
    }
}

extension CaptureHistorySizeLimit {
    func displayName(strings: AppStrings) -> String {
        switch (strings.language, self) {
        case (.zhHans, .fiveHundredMB):
            "500 MB"
        case (.en, .fiveHundredMB):
            "500 MB"
        case (.zhHans, .twoGB):
            "2 GB"
        case (.en, .twoGB):
            "2 GB"
        case (.zhHans, .fiveGB):
            "5 GB"
        case (.en, .fiveGB):
            "5 GB"
        case let (_, .custom(bytes)):
            ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }
    }
}

struct CaptureHistoryConfiguration: Equatable {
    let isEnabled: Bool
    let retention: CaptureHistoryRetention
    let sizeLimit: CaptureHistorySizeLimit

    static func current(defaults: UserDefaults = .standard) -> CaptureHistoryConfiguration {
        CaptureHistoryConfiguration(
            isEnabled: SettingsStore.isCaptureHistoryEnabled(defaults: defaults),
            retention: SettingsStore.captureHistoryRetention(defaults: defaults),
            sizeLimit: SettingsStore.captureHistorySizeLimit(defaults: defaults)
        )
    }
}

struct CaptureHistoryRecord: Codable, Equatable, Identifiable {
    let id: UUID
    let kind: CaptureHistoryKind
    let createdAt: Date
    let filename: String
    let byteSize: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let rect: CGRect
    var screenshotExportFilename: String? = nil

    var screenshotSaveFilename: String {
        screenshotExportFilename
            ?? ScreenshotNaming(calendar: Calendar(identifier: .gregorian), timeZone: .gmt).filename(for: createdAt)
    }
}

final class CaptureHistoryStore {
    private let rootDirectory: URL
    private let fileManager: FileManager
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(
        rootDirectory: URL = CaptureHistoryStore.defaultRootDirectory(),
        fileManager: FileManager = .default
    ) {
        self.rootDirectory = rootDirectory
        self.fileManager = fileManager
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    static func defaultRootDirectory(
        fileManager: FileManager = .default,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> URL {
        let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        // Keep existing history available after the product rename to DewShot.
        let appDirectoryName = bundleIdentifier == "dev.deweyou.dewshot.dev" ? "Frame Dev" : "Frame"
        return applicationSupport
            .appendingPathComponent(appDirectoryName, isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    func addScreenshot(
        pngData: Data,
        imageSize: CGSize,
        rect: CGRect,
        date: Date = Date(),
        configuration: CaptureHistoryConfiguration = .current()
    ) throws -> CaptureHistoryRecord? {
        try addCapture(
            kind: .screenshot,
            data: pngData,
            imageSize: imageSize,
            rect: rect,
            date: date,
            configuration: configuration
        )
    }

    func addCapture(
        kind: CaptureHistoryKind,
        data: Data,
        filenameExtension: String? = nil,
        id: UUID = UUID(),
        imageSize: CGSize,
        rect: CGRect,
        date: Date = Date(),
        screenshotExportFilename: String? = nil,
        configuration: CaptureHistoryConfiguration = .current()
    ) throws -> CaptureHistoryRecord? {
        guard configuration.isEnabled else {
            return nil
        }

        guard data.count <= configuration.sizeLimit.bytes else {
            return nil
        }

        try ensureDirectories()

        let fileExtension = filenameExtension ?? kind.fileExtension
        let filename = "\(id.uuidString).\(fileExtension)"
        let record = CaptureHistoryRecord(
            id: id,
            kind: kind,
            createdAt: date,
            filename: filename,
            byteSize: data.count,
            pixelWidth: Int(imageSize.width.rounded()),
            pixelHeight: Int(imageSize.height.rounded()),
            rect: rect,
            screenshotExportFilename: screenshotExportFilename
        )

        try data.write(to: captureURL(for: record), options: .atomic)
        return try register(record, configuration: configuration)
    }

    private func register(_ record: CaptureHistoryRecord, configuration: CaptureHistoryConfiguration) throws -> CaptureHistoryRecord? {
        let id = record.id
        let date = record.createdAt
        var records: [CaptureHistoryRecord]
        do {
            records = try readRecords()
        } catch {
            try? fileManager.removeItem(at: captureURL(for: record))
            throw error
        }
        records.append(record)
        do {
            try writeRecords(records)
        } catch {
            try? fileManager.removeItem(at: captureURL(for: record))
            throw error
        }
        try cleanup(now: date, configuration: configuration)
        return try readRecords().first { $0.id == id }
    }

    func addScreenshot(
        _ screenshot: CapturedScreenshot,
        date: Date = Date(),
        configuration: CaptureHistoryConfiguration = .current()
    ) throws -> CaptureHistoryRecord? {
        try addCapture(
            kind: .screenshot,
            data: screenshot.pngData,
            id: screenshot.id,
            imageSize: screenshot.image.size,
            rect: screenshot.rect,
            date: date,
            screenshotExportFilename: screenshot.exportFilename,
            configuration: configuration
        )
    }

    @discardableResult
    func saveEditedScreenshot(
        _ screenshot: CapturedScreenshot,
        configuration: CaptureHistoryConfiguration = .current()
    ) throws -> Bool {
        guard configuration.isEnabled else {
            return false
        }
        guard screenshot.pngData.count <= configuration.sizeLimit.bytes else {
            throw CocoaError(.fileWriteOutOfSpace)
        }

        var records = try readRecords()
        guard let index = records.firstIndex(where: { $0.id == screenshot.id && $0.kind == .screenshot }) else {
            return try addScreenshot(screenshot, configuration: configuration) != nil
        }

        let original = records[index]
        let replacement = CaptureHistoryRecord(
            id: original.id,
            kind: original.kind,
            createdAt: original.createdAt,
            filename: "\(UUID().uuidString).png",
            byteSize: screenshot.pngData.count,
            pixelWidth: Int(screenshot.image.size.width.rounded()),
            pixelHeight: Int(screenshot.image.size.height.rounded()),
            rect: screenshot.rect,
            screenshotExportFilename: original.screenshotSaveFilename
        )
        records[index] = replacement
        let retained = retainedRecords(records, now: Date(), configuration: configuration, preserving: replacement.id)
        guard retained.contains(where: { $0.id == replacement.id }) else { return false }

        try screenshot.pngData.write(to: captureURL(for: replacement), options: .atomic)
        do {
            try writeRecords(retained)
        } catch {
            try? fileManager.removeItem(at: captureURL(for: replacement))
            throw error
        }
        try? fileManager.removeItem(at: captureURL(for: original))
        removeUnretainedFiles(records, keeping: retained)
        return true
    }

    // Only copy bytes off the main actor. Publish the index alongside other
    // history operations after the copy, without retaining a stale index.
    @MainActor
    func importRecording(_ recording: CapturedRecording,
                         configuration: CaptureHistoryConfiguration = .current()) async throws -> CaptureHistoryRecord? {
        guard configuration.isEnabled else { return nil }
        let source = recording.fileURL
        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= configuration.sizeLimit.bytes else { return nil }
        let id = UUID()
        let record = CaptureHistoryRecord(
            id: id, kind: .recording, createdAt: Date(),
            filename: id.uuidString + "." + recording.format.fileExtension, byteSize: size,
            pixelWidth: Int(recording.pixelSize.width), pixelHeight: Int(recording.pixelSize.height), rect: recording.rect
        )
        try ensureDirectories()
        let destination = captureURL(for: record)
        do {
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.copyItem(at: source, to: destination)
            }.value
            guard fileManager.fileExists(atPath: destination.path) else { return nil }
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
        return try register(record, configuration: configuration)
    }

    func addRecording(
        data: Data,
        filenameExtension: String,
        pixelSize: CGSize,
        rect: CGRect,
        date: Date = Date(),
        configuration: CaptureHistoryConfiguration = .current()
    ) throws -> CaptureHistoryRecord? {
        try addCapture(
            kind: .recording,
            data: data,
            filenameExtension: filenameExtension,
            imageSize: pixelSize,
            rect: rect,
            date: date,
            configuration: configuration
        )
    }

    func records(kind: CaptureHistoryKind? = nil) throws -> [CaptureHistoryRecord] {
        let records = try readRecords().filter { record in
            kind.map { record.kind == $0 } ?? true
        }
        return records.sorted { first, second in
            if first.createdAt == second.createdAt {
                return first.id.uuidString > second.id.uuidString
            }

            return first.createdAt > second.createdAt
        }
    }

    func data(for record: CaptureHistoryRecord) throws -> Data {
        try Data(contentsOf: captureURL(for: record))
    }

    func fileURL(for record: CaptureHistoryRecord) -> URL {
        captureURL(for: record)
    }

    func delete(recordID: UUID) throws {
        var records = try readRecords()
        guard let record = records.first(where: { $0.id == recordID }) else {
            return
        }

        try? fileManager.removeItem(at: captureURL(for: record))
        records.removeAll { $0.id == recordID }
        try writeRecords(records)
    }

    func clear() throws {
        if fileManager.fileExists(atPath: capturesDirectory.path) {
            try fileManager.removeItem(at: capturesDirectory)
        }
        try ensureDirectories()
        try writeRecords([])
    }

    func cleanup(
        now: Date = Date(),
        configuration: CaptureHistoryConfiguration = .current()
    ) throws {
        let records = try readRecords()
        let retained = retainedRecords(records, now: now, configuration: configuration)
        try writeRecords(retained)
        removeUnretainedFiles(records, keeping: retained)
    }

    private func retainedRecords(
        _ records: [CaptureHistoryRecord],
        now: Date,
        configuration: CaptureHistoryConfiguration,
        preserving recordID: UUID? = nil
    ) -> [CaptureHistoryRecord] {
        let cutoff = configuration.retention.duration.map { now.addingTimeInterval(-$0) } ?? .distantPast
        var retained = records.filter { $0.createdAt >= cutoff }.sorted { $0.createdAt < $1.createdAt }
        var totalBytes = retained.reduce(0) { $0 + $1.byteSize }
        while totalBytes > configuration.sizeLimit.bytes, retained.count > 1,
              let index = retained.firstIndex(where: { $0.id != recordID }) {
            totalBytes -= retained.remove(at: index).byteSize
        }
        return retained
    }

    private func removeUnretainedFiles(_ records: [CaptureHistoryRecord], keeping retained: [CaptureHistoryRecord]) {
        let keptIDs = Set(retained.map(\.id))
        for record in records where !keptIDs.contains(record.id) {
            try? fileManager.removeItem(at: captureURL(for: record))
        }
    }

    private var indexURL: URL {
        rootDirectory.appendingPathComponent("index.json", isDirectory: false)
    }

    private var capturesDirectory: URL {
        rootDirectory.appendingPathComponent("Captures", isDirectory: true)
    }

    private func captureURL(for record: CaptureHistoryRecord) -> URL {
        capturesDirectory.appendingPathComponent(record.filename, isDirectory: false)
    }

    private func ensureDirectories() throws {
        try fileManager.createDirectory(at: capturesDirectory, withIntermediateDirectories: true)
    }

    private func readRecords() throws -> [CaptureHistoryRecord] {
        guard fileManager.fileExists(atPath: indexURL.path) else {
            return []
        }

        let data = try Data(contentsOf: indexURL)
        guard !data.isEmpty else {
            return []
        }

        return try decoder.decode([CaptureHistoryRecord].self, from: data)
    }

    private func writeRecords(_ records: [CaptureHistoryRecord]) throws {
        try ensureDirectories()
        let data = try encoder.encode(records)
        try data.write(to: indexURL, options: .atomic)
    }
}

private extension CaptureHistoryKind {
    var fileExtension: String {
        switch self {
        case .screenshot:
            "png"
        case .recording:
            "mov"
        }
    }
}
