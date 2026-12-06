import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel
    
    var body: some View {
        Group {
            if !app.isAuthenticated {
                StartScreenView()
            } else if app.targetPath == nil {
                SetupView()
            } else {
                MainView()
            }
        }
        .animation(.default, value: app.isAuthenticated)
        .animation(.default, value: app.targetPath)
        
        .overlay(alignment: .top) {
            if let banner = app.statusBanner {
                StatusBanner(data: banner)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(999)
            }
        }
        .animation(.spring(), value: app.statusBanner)
    }
}
