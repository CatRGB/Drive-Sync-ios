//
//  APIClient.swift
//  Drive-Sync
//
//  Created by Josi Salehi on 10.09.25.
//

import Foundation

/// Client für die Kommunikation mit dem AutoSync-Server
actor APIClient {
    
    private var baseURL: URL?
    private var token: String = ""
    private let session: URLSession
    
    // MARK: - Modelle
    struct ListResponse: Codable {
        let entries: [FileEntry]
    }
    
    struct FileEntry: Codable, Identifiable {
        let name: String
        let path: String
        let size: Int?
        let mtime: String?
        let is_dir: Bool
        let etag: String?
        
        var id: String { path }
    }
    
    struct AuthResponse: Codable {
        let token: String
    }
    
    struct RegisterResponse: Codable {
        let id: String
        let username: String
    }
    
    private struct AuthBody: Codable {
        let username: String
        let password: String
    }
    
    enum UploadResult {
        case uploaded
        case alreadyExists
    }
    
    init() {
        self.session = URLSession(configuration: .default)
    }
    
    // MARK: - Konfiguration
    
    /// Konfiguration nach Login oder App-Start
    func configure(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }
    
    /// Reset – beim Logout
    func reset() {
        self.baseURL = nil
        self.token = ""
    }
    
    // MARK: Auth
    func register(baseURL: URL, username: String, password: String) async throws {
        var req = URLRequest(url: baseURL.appendingPathComponent("/v1/auth/register"))
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body = AuthBody(username: username, password: password)
        req.httpBody = try JSONEncoder().encode(body)
        
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw Error_Notification.custom("Keine HTTP-Antwort.")
        }
        
        guard http.statusCode == 201 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw Error_Notification.custom("Registrierung fehlgeschlagen (\(http.statusCode)): \(text)")
        }
    }
    
    func loginUser(baseURL: URL, username: String, password: String) async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("/v1/auth/login_user"))
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body = AuthBody(username: username, password: password)
        req.httpBody = try JSONEncoder().encode(body)
        
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw Error_Notification.custom("Keine HTTP-Antwort.")
        }
        
        guard http.statusCode == 200 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw Error_Notification.custom("Login fehlgeschlagen (\(http.statusCode)): \(text)")
        }
        
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data)
        return decoded.token
    }
    
    // MARK: - Health
    func checkHealth() async -> Bool {
        do {
            let base = try requireBase()
            let url  = base.appendingPathComponent("/v1/health")
            var req = URLRequest(url: url)
            addAuth(to: &req)
            
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return false }
            
            if data.isEmpty { return true }
            
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let s = obj["status"] as? String { return s.lowercased() == "ok" }
                if let ok = obj["ok"] as? Bool { return ok }
            }
            
            if let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               text.lowercased() == "ok" {
                return true
            }
            
            return true
        } catch {
            return false
        }
    }
    
    // MARK: - Dateien / Ordner auflisten
    
    func list(path: String) async throws -> [FileEntry] {
        let base = try requireBase()
        
        var comps = URLComponents(
            url: base.appendingPathComponent("/v1/files"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "path", value: path)]
        
        var req = URLRequest(url: comps.url!)
        addAuth(to: &req)
        
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw Error_Notification.authenticationFailed
        }
        
        return try JSONDecoder().decode(ListResponse.self, from: data).entries
    }
    
    // MARK: - Create Directory
    
    func createDirectory(path: String) async throws {
        let base = try requireBase()
        
        var req = URLRequest(url: base.appendingPathComponent("/v1/dirs"))
        req.httpMethod = "POST"
        addAuth(to: &req)
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["path": path])
        
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw Error_Notification.custom("Keine HTTP-Antwort.")
        }
        
        if http.statusCode == 204 || http.statusCode == 201 { return }
        
        let body = String(data: data, encoding: .utf8) ?? ""
        throw Error_Notification.custom("Ordner anlegen fehlgeschlagen (\(http.statusCode)): \(body)")
    }
    
    // MARK: - Upload (chunked)
    
    struct UploadSession: Decodable {
        let id: String
        let offset: Int64
        let size: Int64
        let path: String
    }
    
    func uploadFile(
        localURL: URL,
        remotePath: String,
        overwrite: Bool = false,
        chunkSize: Int = 8 * 1024 * 1024
    ) async throws -> UploadResult {
        let base = try requireBase()
        
        // Dateigröße
        let size = try FileManager.default
            .attributesOfItem(atPath: localURL.path)[.size] as? NSNumber
        let total = Int64(size?.int64Value ?? 0)
        
        // 1) Upload-Session anlegen
        var sreq = URLRequest(url: base.appendingPathComponent("/v1/uploads"))
        sreq.httpMethod = "POST"
        addAuth(to: &sreq)
        sreq.addValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["path": remotePath, "size": total, "overwrite": overwrite]
        sreq.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (sdata, sresp) = try await session.data(for: sreq)
        guard let shttp = sresp as? HTTPURLResponse else {
            throw Error_Notification.custom("Upload-Session: Keine HTTP-Antwort.")
        }
        
        if shttp.statusCode == 409 {
            return .alreadyExists
        }
        
        guard shttp.statusCode == 201 else {
            let txt = String(data: sdata, encoding: .utf8) ?? "<no body>"
            throw Error_Notification.custom("Upload-Session fehlgeschlagen (\(shttp.statusCode)) für \(remotePath): \(txt)")
        }
        
        let sess = try JSONDecoder().decode(UploadSession.self, from: sdata)
        
        // 3) Chunks senden
        let handle = try FileHandle(forReadingFrom: localURL)
        defer { try? handle.close() }
        
        var sent: Int64 = 0
        while sent < total {
            let remaining = Int(total - sent)
            let bytesToRead = min(chunkSize, remaining)
            
            guard let chunk = try handle.read(upToCount: bytesToRead),
                  !chunk.isEmpty else { break }
            
            var preq = URLRequest(url: base.appendingPathComponent("/v1/uploads/\(sess.id)"))
            preq.httpMethod = "PATCH"
            addAuth(to: &preq)
            preq.addValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            preq.addValue(
                "bytes \(sent)-\(sent + Int64(chunk.count) - 1)/\(total)",
                forHTTPHeaderField: "Content-Range"
            )
            preq.httpBody = chunk
            
            let (pdata, presp) = try await session.data(for: preq)
            guard let phttp = presp as? HTTPURLResponse else {
                throw Error_Notification.custom("Chunk-Upload: Keine HTTP-Antwort. uploadId=\(sess.id)")
            }
            guard phttp.statusCode == 204 else {
                let txt = String(data: pdata, encoding: .utf8) ?? "<no body>"
                throw Error_Notification.custom(
                    "Chunk-Upload fehlgeschlagen (\(phttp.statusCode)) bei \(remotePath) [uploadId=\(sess.id)] sent=\(sent)/\(total): \(txt)"
                )
            }
            
            sent += Int64(chunk.count)
        }
        
        guard sent == total else {
            throw Error_Notification.custom("Upload unvollständig für \(remotePath): \(sent)/\(total) Bytes gesendet")
        }
        
        // 4) Commit
        var creq = URLRequest(url: base.appendingPathComponent("/v1/uploads/\(sess.id)/commit"))
        creq.httpMethod = "POST"
        addAuth(to: &creq)
        
        let (cdata, cresp) = try await session.data(for: creq)
        guard let chttp = cresp as? HTTPURLResponse else {
            throw Error_Notification.custom("Commit: Keine HTTP-Antwort. uploadId=\(sess.id)")
        }
        if (200...299).contains(chttp.statusCode) {
            return .uploaded
        }
        
        if chttp.statusCode == 409 {
            return .alreadyExists
        }
        
        let txt = String(data: cdata, encoding: .utf8) ?? "<no body>"
        
        throw Error_Notification.custom(
            "Commit fehlgeschlagen (\(chttp.statusCode)) für \(remotePath): \(txt)"
        )
    }
}

// MARK: - Praktische Helfer

extension APIClient {
    
    private struct MoveRequest: Codable {
        let from: String
        let to: String
        let overwrite: Bool
    }
    
    /// Stellt sicher, dass baseURL gesetzt ist.
    func requireBase() throws -> URL {
        guard let baseURL = baseURL else {
            throw Error_Notification.serverNotConfigured
        }
        return baseURL
    }
    
    /// Einzelne Datei herunterladen → temporäre Datei-URL
    func downloadFile(path: String) async throws -> URL {
        let base = try requireBase()
        
        var comps = URLComponents(
            url: base.appendingPathComponent("/v1/file"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "path", value: path)]
        
        guard let url = comps.url else {
            throw Error_Notification.urlError
        }
        
        var req = URLRequest(url: url)
        addAuth(to: &req)
        
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw Error_Notification.custom(
                "Download fehlgeschlagen (\((resp as? HTTPURLResponse)?.statusCode ?? -1))."
            )
        }
        
        let ext = (path as NSString).pathExtension
        let tmpName = UUID().uuidString + (ext.isEmpty ? "" : ".\(ext)")
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(tmpName)
        
        try data.write(to: tmpURL, options: .atomic)
        return tmpURL
    }
    
    // Löschen (Datei oder Ordner)
    func delete(path: String) async throws {
        let base = try requireBase()
        var comps = URLComponents(
            url: base.appendingPathComponent("/v1/files"),
            resolvingAgainstBaseURL: false
        )!
        comps.queryItems = [URLQueryItem(name: "path", value: path)]
        
        guard let url = comps.url else {
            throw Error_Notification.urlError
        }
        
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        addAuth(to: &req)
        
        let (_, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw Error_Notification.custom("Löschen fehlgeschlagen.")
        }
    }
    
    /// Datei auf dem Server verschieben/umbenennen
    func moveFile(from: String, to: String, overwrite: Bool = false) async throws {
        let base = try requireBase()
        var req = URLRequest(url: base.appendingPathComponent("/v1/files/move"))
        req.httpMethod = "POST"
        addAuth(to: &req)
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body = MoveRequest(from: from, to: to, overwrite: overwrite)
        req.httpBody = try JSONEncoder().encode(body)
        
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 204 else {
            let txt = String(data: data, encoding: .utf8) ?? ""
            throw Error_Notification.custom(
                "Verschieben fehlgeschlagen (\( (resp as? HTTPURLResponse)?.statusCode ?? -1 )): \(txt)"
            )
        }
    }
    
    /// Nur Ordner zurückgeben (für SetupView)
    func listDirectories(path: String) async throws -> [FileEntry] {
        try await list(path: path).filter { $0.is_dir }
    }
    
    private func addAuth(to req: inout URLRequest) {
        guard !token.isEmpty else { return }
        req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
}
