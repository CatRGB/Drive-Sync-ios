import Foundation
internal import Combine

@MainActor
final class UploadQueueStore: ObservableObject {

    static let shared = UploadQueueStore()

    @Published private(set) var items: [UploadItem] = []

    private let saveURL: URL

    private init() {
        let documents = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first!

        self.saveURL = documents.appendingPathComponent("upload_queue.json")

        load()
    }
    
    // MARK: - Save
    private func save() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: saveURL, options: .atomic)
        } catch {
            print("UploadQueueStore: Speichern fehlgeschlagen: \(error)")
        }
    }
    
    // MARK: - Load
    private func load() {
        guard FileManager.default.fileExists(atPath: saveURL.path) else {
            return
        }
        do {
            let data = try Data(contentsOf: saveURL)
            
            items = try JSONDecoder().decode(
                [UploadItem].self,
                from: data
            )
        } catch {
            print("UploadQueueStore: Laden fehlgeschlagen: \(error)")
        }
    }
    
    private func enqueue(_ item: UploadItem) {
        guard !items.contains(where: { $0.localURL == item.localURL }) else {
            return
        }
        
        items.append(item)
        save()
    }
}
