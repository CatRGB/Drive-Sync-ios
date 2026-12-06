import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
internal import Combine

@MainActor
class PictureSync: ObservableObject {
    
    @Published var showPicker = false
    @Published var selectedItems: [PhotosPickerItem] = []
    @Published var isUploading = false
    @Published var progress: Double = 0
    
    private let app: AppModel
    
    init(app: AppModel) {
        self.app = app
    }
    
    // MARK: - Picker öffnen
    func openPicker() {
        selectedItems = []
        showPicker = true
    }
    
    // MARK: - Upload starten
    func startUpload() async {
        guard !selectedItems.isEmpty else { return }
        
        isUploading = true
        progress = 0
        
        let total = Double(selectedItems.count)
        var index = 0.0
        
        for item in selectedItems {
            index += 1
            
            do {
                try await uploadSingleItem(item)
            } catch {
                print("Fehler beim Upload:", error.localizedDescription)
            }
            
            progress = index / total
        }
        
        isUploading = false
    }
    
    // MARK: - Einzelnes Foto/Video exportieren & hochladen
    private func uploadSingleItem(_ item: PhotosPickerItem) async throws {
        // 1) Daten aus dem Picker holen
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw NSError(
                domain: "PictureSync",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Konnte keine Daten aus dem Medienelement laden."]
            )
        }
        
        // 2) Typ / Dateiendung aus den unterstützten ContentTypes ableiten
        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "dat"
        
        // 3) Einen Dateinamen bauen (z.B. mit Timestamp)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let filename = "IMG_\(stamp).\(ext)"
        
        // 4) Hochladen wie vorher
        try await upload(data: data, filename: filename)
    }
    
    // Daten in tmp-Datei schreiben und über APIClient hochladen
    private func upload(data: Data, filename: String) async throws {
        let targetPath = buildUploadPath(for: filename)
        
        // temporäre Datei
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_" + filename)
        
        try data.write(to: tmpURL, options: .atomic)
        
        // deinen bestehenden APIClient benutzen
        try await app.client.uploadFile(localURL: tmpURL,
                                        remotePath: targetPath,
                                        overwrite: false)
        
        //SyncHistoryStore.shouldAttemptUpload($0.localIdentifier, maxRetries: 50)
        try? FileManager.default.removeItem(at: tmpURL)
    }
    
    // MARK: - Hilfen
    private func buildUploadPath(for filename: String) -> String {
        if let path = app.currentUploadPath, !path.isEmpty {
            return "\(path)/\(filename)"
        }
        return filename
    }
}
