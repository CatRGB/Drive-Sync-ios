import Foundation
import SwiftUI
import BackgroundTasks
import Network
internal import Combine

@MainActor
final class AppModel: ObservableObject {
    @AppStorage("userBiometricLogin") var useBiometricLogin = false
    
    let client = APIClient()
    private let authTokenAccount = "authToken"
    
    @Published var baseURL: URL?
    @Published var authToken: String?
    @Published var isAuthenticated = false
    @Published var targetPath: String?
    @Published var currentUploadPath: String?
    
    // Sync
    @Published var syncStatus = SyncStatus()
    
    // Banner
    @Published var statusBanner: StatusBannerData? = nil
    
    // Netzwerk / Server Status (deine neuen Namen)
    @Published private(set) var hasInternet: Bool = true
    @Published private(set) var isOnWiFi: Bool = true
    @Published private(set) var serverOnline: Bool = false
    
    /// Wird beim ersten Zugriff auf `pictureSync` erzeugt
    lazy var pictureSync: PictureSync = PictureSync(app: self)
    lazy var backgroundPhotoSync = BackgroundPhotoSync(app: self)
    
    // Network Monitor (persistiert)
    private var networkMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "net.monitor")
    
    // Server Monitor Task
    private var serverMonitorTask: Task<Void, Never>?
    private var lowPowerObserver: NSObjectProtocol?
    
    // Banner Queue + Deduping
    private var bannerQueue: [StatusBannerData] = []
    private var bannerTask: Task<Void, Never>? = nil
    private var dedupe: [String: Date] = [:]
    
    
    // MARK: - Banner Queue
    func enqueueBanner(
        icon: String,
        title: String,
        subtitle: String? = nil,
        style: BannerStyle,
        priority: BannerPriority = .normal,
        ttl: TimeInterval = 3,
        dedupeKey: String? = nil,
        dedupeWindow: TimeInterval = 10
    ) {
        if let key = dedupeKey {
            let now = Date()
            if let last = dedupe[key], now.timeIntervalSince(last) < dedupeWindow {
                return
            }
            dedupe[key] = now
        }
        
        let b = StatusBannerData(
            icon: icon,
            title: title,
            subtitle: subtitle,
            style: style,
            priority: priority,
            ttl: ttl,
            dedupeKey: dedupeKey
        )
        
        // Wenn gerade ein Banner sichtbar ist:
        if let current = statusBanner {
            // Nur verdrängen, wenn neuer Banner höhere Priorität hat
            if b.priority > current.priority {
                bannerQueue.insert(current, at: 0)
                statusBanner = b
                restartBannerTimer()
            } else {
                insertIntoQueueByPriority(b)
            }
        } else {
            statusBanner = b
            restartBannerTimer()
        }
    }
    
    private func insertIntoQueueByPriority(_ b: StatusBannerData) {
        // Höhere Priorität zuerst
        let idx = bannerQueue.firstIndex(where: { $0.priority < b.priority }) ?? bannerQueue.count
        bannerQueue.insert(b, at: idx)
    }
    
    private func restartBannerTimer() {
        bannerTask?.cancel()
        guard let current = statusBanner else { return }
        
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(current.ttl))
            await MainActor.run {
                withAnimation(.spring()) {
                    self?.statusBanner = nil
                }
                self?.showNextBannerIfAny()
            }
        }
    }
    
    private func showNextBannerIfAny() {
        guard statusBanner == nil else { return }
        guard !bannerQueue.isEmpty else { return }
        
        let next = bannerQueue.removeFirst()
        withAnimation(.spring()) {
            statusBanner = next
        }
        restartBannerTimer()
    }
    
    func showBanner(icon: String, title: String, subtitle: String?, style: BannerStyle) {
        enqueueBanner(
            icon: icon,
            title: title,
            subtitle: subtitle,
            style: style,
            priority: .normal,
            ttl: 3,
            dedupeKey: nil
        )
    }
    
    
    // MARK: - Monitoring
    func startLowPowerMonitoring() {
        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let on = ProcessInfo.processInfo.isLowPowerModeEnabled
            
            if on {
                self.enqueueBanner(
                    icon: "battery.25",
                    title: "Hintergrund-Sync pausiert",
                    subtitle: "Stromsparmodus aktiv",
                    style: .warning,
                    priority: .high,
                    ttl: 4,
                    dedupeKey: "lowpower_on",
                    dedupeWindow: 15
                )
            } else {
                self.enqueueBanner(
                    icon: "battery.100.bolt",
                    title: "Sync wird fortgesetzt",
                    subtitle: "Stromsparmodus deaktiviert",
                    style: .success,
                    priority: .normal,
                    ttl: 3,
                    dedupeKey: "lowpower_off",
                    dedupeWindow: 15
                )
            }
        }
    }
    
    func startNetworkMonitoring() {
        // nicht doppelt starten
        if networkMonitor != nil { return }
        
        let monitor = NWPathMonitor()
        networkMonitor = monitor
        
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            
            let reachable = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi)
            
            Task { @MainActor in
                let prevReachable = self.hasInternet
                let prevWiFi = self.isOnWiFi
                
                self.hasInternet = reachable
                self.isOnWiFi = wifi
                
                // Banner: Internet weg
                if prevReachable == true && reachable == false {
                    self.enqueueBanner(
                        icon: "wifi.slash",
                        title: "Keine Internetverbindung",
                        subtitle: "Sync pausiert",
                        style: .error,
                        priority: .high,
                        ttl: 4,
                        dedupeKey: "net_offline",
                        dedupeWindow: 15
                    )
                }
                
                // Banner: Internet wieder da
                if prevReachable == false && reachable == true {
                    self.enqueueBanner(
                        icon: "wifi",
                        title: "Internetverbindung wieder da",
                        subtitle: "Sync kann fortgesetzt werden",
                        style: .success,
                        priority: .high,
                        ttl: 3,
                        dedupeKey: "net_online",
                        dedupeWindow: 15
                    )
                }
                
                // Optional: Wechsel WLAN <-> Mobil (nur wenn online)
                if reachable && prevWiFi != wifi {
                    self.enqueueBanner(
                        icon: wifi ? "wifi" : "antenna.radiowaves.left.and.right",
                        title: wifi ? "WLAN verbunden" : "Mobile Daten aktiv",
                        subtitle: nil,
                        style: .info,
                        priority: .low,
                        ttl: 2,
                        dedupeKey: "net_type",
                        dedupeWindow: 10
                    )
                }
            }
        }
        
        monitor.start(queue: monitorQueue)
    }
    
    func stopNetworkMonitoring() {
        networkMonitor?.cancel()
        networkMonitor = nil
    }
    
    func startServerMonitoring(interval: TimeInterval = 10) {
        serverMonitorTask?.cancel()
        
        serverMonitorTask = Task.detached { [weak self] in
            guard let self else { return }
            let clock = ContinuousClock()
            
            while !Task.isCancelled {
                // nur wenn eingeloggt (sonst spam)
                if await self.isAuthenticated == false {
                    try? await clock.sleep(for: .seconds(interval))
                    continue
                }
                
                let online = (try? await self.client.checkHealth()) ?? false
                
                await MainActor.run {
                    let prev = self.serverOnline
                    self.serverOnline = online
                    
                    if prev != online {
                        if online {
                            self.enqueueBanner(
                                icon: "checkmark.circle.fill",
                                title: "Server wieder erreichbar",
                                subtitle: "Sync kann fortgesetzt werden",
                                style: .success,
                                priority: .high,
                                ttl: 3,
                                dedupeKey: "server_online",
                                dedupeWindow: 15
                            )
                        } else {
                            self.enqueueBanner(
                                icon: "exclamationmark.triangle.fill",
                                title: "Server nicht erreichbar",
                                subtitle: "Bitte später erneut versuchen",
                                style: .warning,
                                priority: .high,
                                ttl: 4,
                                dedupeKey: "server_offline",
                                dedupeWindow: 15
                            )
                        }
                    }
                }
                
                try? await clock.sleep(for: .seconds(interval))
            }
        }
    }
    
    func stopServerMonitoring() {
        serverMonitorTask?.cancel()
        serverMonitorTask = nil
    }
    
    func refreshServerStatus() async {
        guard isAuthenticated else { return }
        
        let ok = (try? await client.checkHealth()) ?? false
        let prev = serverOnline
        serverOnline = ok
        
        if prev != ok {
            if ok {
                enqueueBanner(
                    icon: "checkmark.circle.fill",
                    title: "Server wieder online",
                    subtitle: "Sync kann fortgesetzt werden",
                    style: .success,
                    priority: .high,
                    ttl: 3,
                    dedupeKey: "server_online_manual",
                    dedupeWindow: 10
                )
            } else {
                enqueueBanner(
                    icon: "exclamationmark.triangle.fill",
                    title: "Server offline",
                    subtitle: "Warte auf Verbindung…",
                    style: .warning,
                    priority: .high,
                    ttl: 4,
                    dedupeKey: "server_offline_manual",
                    dedupeWindow: 10
                )
            }
        }
    }
    
    
    // MARK: - Zielpfad setzen / löschen
    func setTargetPath(_ path: String?) {
        if let path {
            targetPath = path
            UserDefaults.standard.set(path, forKey: "targetPath")
        } else {
            targetPath = nil
            UserDefaults.standard.removeObject(forKey: "targetPath")
        }
    }
    
    // MARK: - Bootstrap (App-Start)
    func bootstrap() async {
        guard let urlStr = UserDefaults.standard.string(forKey: "serverURL"),
           let token = KeychainService.load(account: authTokenAccount),
           let url = URL(string: urlStr) else {
            return
        }
        
        if useBiometricLogin && BiometricAuth.canUseBiometrics() {
            let ok = await BiometricAuth.authenticate(
                reason: "Drive-Sync Login entsperren"
            )
            
            guard ok else {
                await client.reset()
                baseURL = nil
                authToken = nil
                isAuthenticated = false
                return
            }
        }
            
        await client.configure(baseURL: url, token: token)
        baseURL = url
        authToken = token
        isAuthenticated = true
        targetPath = UserDefaults.standard.string(forKey: "targetPath")
        
        SyncHistoryStore.recoverInterruptedUploads()
    }
    
    // MARK: - Login
    func login(urlString: String, username: String, password: String) async throws {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" else {
            throw Error_Notification.urlError
        }
        
        let token = try await client.loginUser(
            baseURL: url,
            username: username,
            password: password
        )
        
        await client.configure(baseURL: url, token: token)
        
        let ok = await client.checkHealth()
        guard ok else {
            throw Error_Notification.authenticationFailed
        }
        
        UserDefaults.standard.set(url.absoluteString, forKey: "serverURL")
        try KeychainService.save(token, account: authTokenAccount)
        
        baseURL = url
        authToken = token
        isAuthenticated = true
    }
    
    // MARK: - Register
    func register(urlString: String, username: String, password: String) async throws {
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https" else {
            throw Error_Notification.urlError
        }
        
        try await client.register(baseURL: url, username: username, password: password)
    }
    
    func connect(urlString: String, token: String) async throws {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" else {
            throw Error_Notification.urlError
        }
        
        await client.configure(baseURL: url, token: token)
        let ok = await client.checkHealth()
        guard ok else {
            throw Error_Notification.authenticationFailed
        }
        
        UserDefaults.standard.set(url.absoluteString, forKey: "serverURL")
        try KeychainService.save(token, account: authTokenAccount)
        
        baseURL = url
        authToken = token
        isAuthenticated = true
    }
    
    // MARK: - Logout
    func logout() async {
        UserDefaults.standard.removeObject(forKey: "serverURL")
        KeychainService.delete(account: authTokenAccount)
        UserDefaults.standard.removeObject(forKey: "targetPath")
        
        await client.reset()
        baseURL = nil
        authToken = nil
        targetPath = nil
        isAuthenticated = false
    }
    
    // MARK: - Sync
    func syncStart(_ title: String) {
        syncStatus = .init(phase: .syncing, progress: 0, title: title)
    }
    
    func syncUploading(current: Int, total: Int) {
        let p = total > 0 ? Double(current) / Double(total) : 0
        syncStatus = .init(phase: .uploading(current: current, total: total), progress: p, title: "Upload\(current)\(total)")
    }
    
    func syncDone() {
        syncStatus = .init(phase: .done, progress: 1, title: "FERTIG")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            self.syncStatus = .init()
        }
    }
    
    func syncFaild(_ message: String) {
        syncStatus = .init(phase: .error(message), progress: 0, title: "Fehler")
    }
}


// MARK: - Last Sync (pro Zielpfad persistent)
extension AppModel {
    private func lastSyncKey(for path: String) -> String { "lastSync:\(path)" }
    
    func loadLastSync(for path: String) -> Date? {
        let key = lastSyncKey(for: path)
        if let ts = UserDefaults.standard.object(forKey: key) as? TimeInterval {
            return Date(timeIntervalSince1970: ts)
        }
        return nil
    }
    
    func saveLastSync(_ date: Date, for path: String) {
        let key = lastSyncKey(for: path)
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: key)
    }
}
