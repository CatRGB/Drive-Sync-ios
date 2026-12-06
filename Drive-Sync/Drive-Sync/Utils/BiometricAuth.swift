//
//  BiometricAuth.swift
//  Drive-Sync
//
//  Created by Josi on 11.05.26.
//

import Foundation
import LocalAuthentication

enum BiometricAuth {
    static func canUseBiometrics() -> Bool {
        let context = LAContext()
        var error: NSError?
        
        return context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &error
        )
    }
    
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Abbrechen"
        
        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            )
        } catch {
            return false
        }
    }
}
