import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    
    @AppStorage("bgSyncLimit") private var bgSyncLimit: Int = 10
    @AppStorage("bgSyncWiFiOnly") private var bgSyncWiFiOnly: Bool = true
    @AppStorage("bgSyncRequiresPower") private var bgSyncRequiresPower: Bool = false
    @AppStorage("bgSyncPauseOnLowPower") private var bgSyncPauseOnLowPower: Bool = false
    @AppStorage("bgSyncUploadPath") private var bgSyncUploadPath: String = ""
    
    @State private var showFolderPicker = false
    @State private var showResetSyncAlert = false
    
    var body: some View {
        Form {
            Section("Hintergrund-Sync") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Limit pro Durchlauf")
                        Spacer()
                        Text("\(bgSyncLimit)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    
                    Slider(
                        value: Binding(
                            get: { Double(bgSyncLimit) },
                            set: { bgSyncLimit = Int($0.rounded()) }
                        ),
                        in: 1...50,
                        step: 1
                    )
                    
                    Text("Legt fest, wie viele neue Fotos/Videos pro Sync maximal hochgeladen werden.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            
            Section("Sync") {

                Button(role: .destructive) {
                    showResetSyncAlert = true
                } label: {
                    Label("Sync-Historie zurücksetzen",
                          systemImage: "trash")
                }
                .confirmationDialog(
                    "Sync-Historie wirklich löschen?",
                    isPresented: $showResetSyncAlert
                ) {
                    Button("Zurücksetzen", role: .destructive) {
                        SyncHistoryStore.reset()
                    }

                    Button("Abbrechen", role: .cancel) { }
                } message: {
                    Text("Beim nächsten Sync werden alle Fotos und Videos erneut hochgeladen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            
            Section("Netzwerk Einstellungen") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Nur über WLAN synchronisieren")
                        Spacer()
                        Toggle(isOn: $bgSyncWiFiOnly) {
                            Text(bgSyncWiFiOnly
                                 ? "Sync läuft nur, wenn du im WLAN bist."
                                 : "Sync darf auch über mobile Daten laufen.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        
                    }
                    HStack {
                        Toggle(isOn: $bgSyncPauseOnLowPower) {
                            Text(bgSyncPauseOnLowPower
                                 ? "Sync wied Pausiert."
                                 : "Sync darf auch im Energiesparmodus laufen")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    
                    HStack {
                        Toggle(isOn: $app.useBiometricLogin) {
                            Label("Bio-Authentifizierung", systemImage: "faceid")
                        }
                    }
                }
            }
            
            Section("Zielordner") {
                HStack {
                    Text("Background-Sync nach")
                    Spacer()
                    Text(bgSyncUploadPath.isEmpty ? (app.targetPath ?? "–") : bgSyncUploadPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                
                Button {
                    showFolderPicker = true
                } label: {
                    Label("Ordner auswählen", systemImage: "folder.badge.gearshape")
                }
                
                if !bgSyncUploadPath.isEmpty {
                    Button(role: .destructive) {
                        bgSyncUploadPath = ""
                    } label: {
                        Label("Zurück auf Root-Ziel", systemImage: "arrow.uturn.backward")
                    }
                }
            }
            .sheet(isPresented: $showFolderPicker) {
                NavigationStack {
                    FolderPickerView(title: "Upload-Ziel wählen") { selected in
                        bgSyncUploadPath = selected
                        showFolderPicker = false
                    }
                    .environmentObject(app)
                }
            }
        }
        .navigationTitle("Einstellungen")
    }
}
