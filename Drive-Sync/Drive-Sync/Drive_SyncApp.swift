//
//  Drive_SyncApp.swift
//  Drive-Sync
//
//  Created by Josi Salehi on 10.09.25.
//

import SwiftUI

@main
struct Drive_SyncApp: App {
    @StateObject private var app = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.pictureSync)
                .task {
                    app.startLowPowerMonitoring()
                    app.startNetworkMonitoring()
                    app.startServerMonitoring()
                    await app.bootstrap()
                    await app.backgroundPhotoSync.runOnce()
                    BackgroundTaskManager.shared.register(app: app)
                }
        }
    }
}
