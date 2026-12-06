// ErrorNotification.swift
// Drive-Sync

import Foundation

enum Error_Notification: Error {
    case serverNotConfigured
    case authenticationFailed
    case urlError
    case networkError(String)
    case custom(String)
    
    /// Menschlich lesbare Beschreibung
    var message: String {
        switch self {
        case .serverNotConfigured:
            return "Server ist nicht konfiguriert."
        case .authenticationFailed:
            return "Authentifizierung fehlgeschlagen."
        case .urlError:
            return "Bitte eine gültige HTTPS-URL eingeben."
        case .networkError(let details):
            return "Netzwerkfehler: \(details)"
        case .custom(let msg):
            return msg
        }
    }
}
