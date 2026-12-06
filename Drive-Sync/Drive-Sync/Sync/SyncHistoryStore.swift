//
//  SyncHistoryStore.swift
//  Drive-Sync
//
//  Created by Josi on 11.05.26.
//

import Foundation

enum SyncAssetState: String, Codable {
    case pending
    case uploading
    case uploaded
    case failed
}

struct SyncAssetRecord: Codable, Identifiable {
    let id: String
    var state: SyncAssetState
    var remotePath: String?
    var lastError: String?
    var retryCount: Int
    var updatedAt: Date
}

enum SyncHistoryStore {
    private static let key = "BackgroundPhotoSync.assetRecords"

    static func load() -> [String: SyncAssetRecord] {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return [:]
        }

        do {
            return try JSONDecoder().decode([String: SyncAssetRecord].self, from: data)
        } catch {
            print("SyncHistoryStore: Failed to load: \(error.localizedDescription)")
            return [:]
        }
    }

    static func save(_ records: [String: SyncAssetRecord]) {
        do {
            let data = try JSONEncoder().encode(records)
            UserDefaults.standard.set(data, forKey: key)
        } catch {
            print("SyncHistoryStore: Failed to save: \(error.localizedDescription)")
        }
    }

    static func hasUploaded(_ id: String) -> Bool {
        load()[id]?.state == .uploaded
    }

    static func markPending(_ id: String, remotePath: String? = nil) {
        var records = load()
        let oldRetryCount = records[id]?.retryCount ?? 0

        records[id] = SyncAssetRecord(
            id: id,
            state: .pending,
            remotePath: remotePath ?? records[id]?.remotePath,
            lastError: nil,
            retryCount: oldRetryCount,
            updatedAt: Date()
        )

        save(records)
    }

    static func markUploading(_ id: String, remotePath: String?) {
        var records = load()
        let oldRetryCount = records[id]?.retryCount ?? 0

        records[id] = SyncAssetRecord(
            id: id,
            state: .uploading,
            remotePath: remotePath,
            lastError: nil,
            retryCount: oldRetryCount,
            updatedAt: Date()
        )

        save(records)
    }

    static func markUploaded(_ id: String, remotePath: String?) {
        var records = load()

        records[id] = SyncAssetRecord(
            id: id,
            state: .uploaded,
            remotePath: remotePath,
            lastError: nil,
            retryCount: 0,
            updatedAt: Date()
        )

        save(records)
    }

    static func markFailed(_ id: String, error: String) {
        var records = load()
        let oldRetryCount = records[id]?.retryCount ?? 0

        records[id] = SyncAssetRecord(
            id: id,
            state: .failed,
            remotePath: records[id]?.remotePath,
            lastError: error,
            retryCount: oldRetryCount + 1,
            updatedAt: Date()
        )

        save(records)
    }

    static func recoverInterruptedUploads() {
        var records = load()

        for (id, record) in records {
            if record.state == .uploading {
                records[id]?.state = .pending
                records[id]?.updatedAt = Date()
            }
        }

        save(records)
    }
    
    static func shouldAttemptUpload(_ id: String, maxRetries: Int = 5) -> Bool {
        guard let record = load()[id] else {
            return true
        }

        if record.state == .uploaded {
            return false
        }

        return record.retryCount < maxRetries
    }
    
    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

