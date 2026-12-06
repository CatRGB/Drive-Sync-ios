import BackgroundTasks
import SwiftUI

final class BackgroundTaskManager {
    @AppStorage("bgSyncRequiresPower") private var bgSyncRequiresPower: Bool = false
    
    static let shared = BackgroundTaskManager()
    
    private var app: AppModel?
    
    private let photoSyncTaskId = "de.drivesync.backgroundphotosync"
    
    private init() {}
    
    // MARK: - Registration (App-Start)
    func register(app: AppModel) {
        self.app = app
        
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: photoSyncTaskId,
            using: nil
        ) { task in
            self.handlePhotoSync(task: task as! BGProcessingTask)
        }
    }
    
    // MARK: - Scheduling
    func schedulePhotoSync() {
        let request = BGProcessingTaskRequest(
            identifier: photoSyncTaskId
        )
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        
        do {
            try BGTaskScheduler.shared.submit(request)
            print("✅ BGPhotoSync scheduled")
        } catch {
            print("❌ BGPhotoSync submit failed:", error.localizedDescription)
        }
    }
    
    // MARK: - Execution
    private func handlePhotoSync(task: BGProcessingTask) {
        guard let app else {
            task.setTaskCompleted(success: false)
            return
        }
        
        task.expirationHandler = {
            print("⏱ BGPhotoSync expired")
        }
        
        Task {
            await app.backgroundPhotoSync.runOnce()
            task.setTaskCompleted(success: true)
            self.schedulePhotoSync() // 🔁 reschedule
        }
    }
}
