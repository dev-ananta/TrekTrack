//
//  SecureStorage.swift
//  TrekTrack
//
//  Created by Anant Parikh on 12/18/26.
//

import Foundation
import os

// MARK: - Logging

/// App logs. Never log coordinates or other location data.
nonisolated enum TrekLog {
    static let storage = Logger(subsystem: "TrekTrack", category: "storage")
    static let location = Logger(subsystem: "TrekTrack", category: "location")
}

// MARK: - Protected file storage

/// Reads and writes TrekTrack's location data with iOS Data Protection,
/// atomically (no half-written files), and kept out of device backups.
nonisolated enum SecureStorage {
    enum Protection {
        /// Encrypted whenever the device is locked. Used for journey history.
        case whileUnlocked
        /// Readable once the device has been unlocked since boot. Used for the
        /// in-progress journey, which must keep saving while the phone is locked.
        case afterFirstUnlock
    }

    static let historyFile = "journeys.json"
    static let draftFile = "in-progress-journey.json"

    /// Location history stays on this device only. Set to false to allow it in backups.
    static let excludeFromBackup = true

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "TrekTrack", directoryHint: .isDirectory)
    }

    static func url(for fileName: String) -> URL {
        directory.appending(path: fileName)
    }

    static func write<T: Encodable>(_ value: T, to fileName: String, protection: Protection) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let data = try JSONEncoder().encode(value)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS) || os(visionOS)
        switch protection {
        case .whileUnlocked: options.insert(.completeFileProtection)
        case .afterFirstUnlock: options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        }
        #endif

        var fileURL = url(for: fileName)
        try data.write(to: fileURL, options: options)

        if excludeFromBackup {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? fileURL.setResourceValues(values)
        }
    }

    /// Returns nil when the file doesn't exist yet.
    /// Throws `DecodingError` when the file is damaged, other errors when it can't be read
    /// right now (for example the device is locked).
    static func read<T: Decodable>(_ type: T.Type, from fileName: String) throws -> T? {
        let fileURL = url(for: fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func delete(_ fileName: String) throws {
        let fileURL = url(for: fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }

    /// Moves a damaged file aside instead of overwriting it.
    static func quarantine(_ fileName: String) {
        let stamp = Int(Date.now.timeIntervalSince1970)
        let backup = url(for: "\(fileName).damaged-\(stamp)")
        do {
            try FileManager.default.moveItem(at: url(for: fileName), to: backup)
        } catch {
            TrekLog.storage.error("Couldn't move damaged file aside: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Deletes the saved draft, but only if it belongs to this journey.
    static func deleteDraft(matching id: UUID) {
        guard let draft = try? read(Journey.self, from: draftFile), draft.id == id else { return }
        try? delete(draftFile)
    }

    /// Removes the history file and any damaged copies of it.
    static func deleteHistoryFiles() throws {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)) else { return }
        for name in names where name.hasPrefix("journeys") {
            try fileManager.removeItem(at: directory.appending(path: name))
        }
    }
}

// MARK: - Background writer

/// Does every journey file write off the main thread, one at a time,
/// so saving never stutters the UI and an older save can't overwrite a newer one.
actor JourneyDiskWriter {
    static let shared = JourneyDiskWriter()

    private var lastHistoryGeneration = 0
    private var clearedDraftIDs: Set<UUID> = []

    func writeHistory(_ journeys: [Journey], generation: Int) throws {
        guard generation > lastHistoryGeneration else { return }   // a newer save already won
        try SecureStorage.write(journeys, to: SecureStorage.historyFile, protection: .whileUnlocked)
        lastHistoryGeneration = generation
    }

    func deleteHistory(generation: Int) throws {
        lastHistoryGeneration = max(lastHistoryGeneration, generation)
        try SecureStorage.deleteHistoryFiles()
    }

    func writeDraft(_ draft: Journey) {
        guard !clearedDraftIDs.contains(draft.id) else { return }    // journey already finished or discarded
        do {
            try SecureStorage.write(draft, to: SecureStorage.draftFile, protection: .afterFirstUnlock)
        } catch {
            TrekLog.storage.error("Couldn't save journey draft: \(error.localizedDescription, privacy: .public)")
        }
    }

    func clearDraft(id: UUID) {
        clearedDraftIDs.insert(id)
        SecureStorage.deleteDraft(matching: id)
    }
}
