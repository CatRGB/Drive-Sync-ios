import Foundation

struct UploadItem: Identifiable, Codable {
    
    enum State: String, Codable {
        case pending
        case uploading
        case failed
    }
    
    let id: UUID
    let assetIdentifier: String
    let localURL: URL
    let remotePath: String
    
    var state: State
    var retryCount: Int
    
    init(
        assetIdentifier: String,
        localURL: URL,
        remotePath: String
    ) {
        self.id = UUID()
        self.assetIdentifier = assetIdentifier
        self.localURL = localURL
        self.remotePath = remotePath
        self.state = .pending
        self.retryCount = 0
        
    }
}
