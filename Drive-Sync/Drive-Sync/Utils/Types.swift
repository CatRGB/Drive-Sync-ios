import SwiftUI
import Foundation

enum SyncPhase: Equatable {
    case idle
    case syncing
    case uploading(current: Int, total: Int)
    case done
    case error(String)
}

struct SyncStatus: Equatable {
    var phase: SyncPhase = .idle
    var progress: Double = 0
    var title: String = ""
}


// MARK: - Banner
enum BannerStyle {
    case info
    case success
    case warning
    case error
    
    var tint: Color {
        switch self {
        case .info:    return .blue
        case .success: return .green
        case .warning: return .orange
        case .error:   return .red
        }
    }
}

enum BannerPriority: Int, Comparable {
    case low = 0
    case normal = 1
    case high = 2
    
    static func < (lhs: BannerPriority, rhs: BannerPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct StatusBannerData: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let title: String
    let subtitle: String?
    let style: BannerStyle
    let priority: BannerPriority
    let ttl: TimeInterval
    let dedupeKey: String?
}

extension String {
    var fileExtensionLowercased: String {
        (self as NSString).pathExtension.lowercased()
    }
    
    var isImageFile: Bool {
        ["png","jpg","jpeg","heic","heif","gif","bmp","tif","tiff","webp","j2k"].contains(fileExtensionLowercased)
    }
    
    var isVideoFile: Bool {
        ["mp4","mov","m4v","avi","mkv"].contains(fileExtensionLowercased)
    }
    
    var isPreviewableMedia: Bool {
        isImageFile || isVideoFile
    }
}
