import SwiftUI
import Foundation
import Photos
import BackgroundTasks
import Network

@MainActor
final class BackgroundPhotoSync {
    
    private let app: AppModel
    
    @AppStorage("bgSyncLimit") private var bgSyncLimit: Int = 10
    @AppStorage("bgSyncWiFiOnly") private var bgSyncWiFiOnly: Bool = true
    @AppStorage("bgSyncPauseOnLowPower") private var bgSyncPauseOnLowPower: Bool = false
    @AppStorage("bgSyncUploadPath") private var bgSyncUploadPath: String = ""
    
    private let lastSyncDateKey = "BackgroundPhotoSync.lastDate"
    private let lastSyncIdKey   = "BackgroundPhotoSync.lastLocalId"
    private let lastLowPowerKey = "BackgroundPhotoSync.lastLowPowerData"
    
    init(app: AppModel) {
        self.app = app
    }
    
    private var resolvedLimit: Int {
        max(1, min(bgSyncLimit, 50))
    }
    
    func isOnWiFi() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "wifi.monito")
            
            monitor.pathUpdateHandler = { path in
                monitor.cancel()
                cont.resume(returning: path.status == .satisfied && path.usesInterfaceType(.wifi))
            }
            monitor.start(queue: queue)
        }
    }
    
    func isLowPower() -> Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    
    func runOnce() async {
        
        if bgSyncPauseOnLowPower && isLowPower() {
            app.enqueueBanner(
                icon: "battery.25",
                title: "Hintergrund-Sync pausiert",
                subtitle: "Stromsparmodus aktiv",
                style: .warning,
                priority: .high,
                ttl: 4,
                dedupeKey: "lowpower_on",
                dedupeWindow: 15
            )
            return
        }
        // 0) WiFi-only Regel
        if bgSyncWiFiOnly {
            let wifi = await isOnWiFi()
            guard wifi else {
                app.enqueueBanner(
                    icon: "wifi.slash",
                    title: "Hintergrund-Sync pausiert",
                    subtitle: "WLAN erforderlich",
                    style: .warning,
                    priority: .high,
                    ttl: 3,
                    dedupeKey: "bg_wifi_required",
                    dedupeWindow: 20
                )
                return
            }
        }
        
        // 1) Foto Permission
        guard await ensurePhotoPermission() else {
            app.enqueueBanner(
                icon: "photo.badge.exclamationmark",
                title: "Kein Foto-Zugriff",
                subtitle: "Bitte Berechtigung prüfen",
                style: .error,
                priority: .high,
                ttl: 4,
                dedupeKey: "bg_no_photos_perm",
                dedupeWindow: 30
            )
            return
        }
        
        // 2) Auth
        guard app.isAuthenticated else { return }
        
        // 3) Internet / Server Checks (mit Bannern)
        if app.hasInternet == false {
            app.enqueueBanner(
                icon: "wifi.slash",
                title: "Keine Internetverbindung",
                subtitle: "Sync pausiert",
                style: .error,
                priority: .high,
                ttl: 4,
                dedupeKey: "bg_net_offline",
                dedupeWindow: 20
            )
            return
        }
        
        let ok = (try? await app.client.checkHealth()) ?? false
        guard ok else {
            app.enqueueBanner(
                icon: "exclamationmark.triangle.fill",
                title: "Server nicht erreichbar",
                subtitle: "Bitte später erneut versuchen",
                style: .warning,
                priority: .high,
                ttl: 4,
                dedupeKey: "bg_server_offline",
                dedupeWindow: 20
            )
            return
        }
        
        app.enqueueBanner(
            icon: "arrow.triangle.2.circlepath",
            title: "Sync wird fortgesetzt",
            subtitle: bgSyncWiFiOnly ? "WLAN verbunden" : "Verbindung ok",
            style: .success,
            priority: .low,
            ttl: 2,
            dedupeKey: "bg_sync_resume",
            dedupeWindow: 30
        )
        
        let allAssets = fetchAllAssets()

        let assets = allAssets
            .filter { SyncHistoryStore.shouldAttemptUpload($0.localIdentifier) }
        
        
        let batch = Array(assets.prefix(resolvedLimit))
        
        print("BackgroundSync: \(assets.count) neue Assets (Limit: \(resolvedLimit)) -> werde \(batch.count) versuchen")
        
        guard !batch.isEmpty else {
            print("Keine neuen Fotos/Videos seit letztem Sync")
            return
        }
        
        var successCount = 0
        var lastSuccess: (Date, String)?
        
        let total = batch.count
        var done = 0
        
        await MainActor.run { self.app.syncUploading(current: 0, total: total) }
        
        for asset in batch {
            let assetId = asset.localIdentifier
            let originalName = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? "unknown"
            let remotePath = buildUploadPath(for: originalName)

            SyncHistoryStore.markUploading(assetId, remotePath: remotePath)

            do {
                let result = try await upload(asset: asset)

                switch result {
                case .uploaded:
                    print("✅ Hochgeladen: \(remotePath)")

                case .alreadyExists:
                    print("ℹ️ Bereits vorhanden: \(remotePath)")
                }

                SyncHistoryStore.markUploaded(assetId, remotePath: remotePath)

                successCount += 1
                done += 1
                
                lastSuccess = (
                    asset.creationDate ?? Date(),
                    asset.localIdentifier
                )

                await MainActor.run {
                    self.app.syncUploading(current: done, total: total)
                }

            } catch {
                SyncHistoryStore.markFailed(assetId, error: error.localizedDescription)

                done += 1

                await MainActor.run {
                    self.app.syncUploading(current: done, total: total)
                }

                print("⚠️ Upload error:", error.localizedDescription)
                print("⚠️ Full error:", String(describing: error))
                print("⚠️ Upload error debug", String(reflecting: error))
            }
        }
        
        if successCount > 0 {
            app.syncDone()
        } else {
            app.syncFaild("Keine Datei erfolgreich synchronisiert.")
        }
        
        
        if let lastSuccess {
            saveLastSyncState(date: lastSuccess.0, id: lastSuccess.1)
            print("✅ lastSyncState aktualisiert (Uploads: \(successCount))")
        } else {
            print("⚠️ Kein erfolgreicher Upload -> lastSyncState bleibt unverändert")
        }
    }
        
        // MARK: - Permission
        private func ensurePhotoPermission() async -> Bool {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            
            switch status {
            case .authorized, .limited:
                return true
            case .notDetermined:
                let newStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                return newStatus == .authorized || newStatus == .limited
            default:
                return false
            }
        }
        
        // MARK: - Upload
    private func upload(asset: PHAsset) async throws -> APIClient.UploadResult {
        let (tmpURL, filename) = try await exportFile(from: asset)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let normalPath = buildUploadPath(for: filename)

        return try await app.client.uploadFile(
            localURL: tmpURL,
            remotePath: normalPath,
            overwrite: false
        )
    }
        
        // MARK: - State
    private func loadLastSyncState() -> (date: Date, id: String)? {
        guard let ts = UserDefaults.standard.object(forKey: lastSyncDateKey) as? TimeInterval else {
            return nil
        }
        let date = Date(timeIntervalSince1970: ts)
        let id = UserDefaults.standard.string(forKey: lastSyncIdKey) ?? ""
        return (date, id)
    }
    
    private func saveLastSyncState(date: Date, id: String) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: lastSyncDateKey)
        UserDefaults.standard.set(id, forKey: lastSyncIdKey)
    }
        
        // MARK: - Fetch
    private func fetchAllAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: true)
        ]

        let result = PHAsset.fetchAssets(with: options)

        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)

        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        return assets
    }
        
        // MARK: - Export
        
        private func exportFile(from asset: PHAsset) async throws -> (URL, String) {
            let resources = PHAssetResource.assetResources(for: asset)
            guard let mainRes = resources.first else {
                throw NSError(domain: "BackgroundPhotoSync", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Kein Asset-Resource gefunden"])
            }
            
            let filename = mainRes.originalFilename
            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "_" + filename)
            
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().writeData(for: mainRes, toFile: tmpURL, options: options) { error in
                    if let error {
                        print("❌ Photo export faild", error.localizedDescription)
                        cont.resume(throwing: error)
                    }
                    else {
                        cont.resume(returning: ())
                    }
                }
            }
            
            return (tmpURL, filename)
        }
        
        // MARK: - Path
    private func buildUploadPath(for filename: String) -> String {
        // 1) Fixes Ziel aus Settings (FolderPicker)
        if !bgSyncUploadPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(bgSyncUploadPath)/\(filename)"
        }
        
        if let path = app.currentUploadPath, !path.isEmpty {
            return "\(path)/\(filename)"
        }
        
        // 3) fallback: targetPath
        if let base = app.targetPath, !base.isEmpty {
            return "\(base)/\(filename)"
        }
        
        return filename
    }
}
