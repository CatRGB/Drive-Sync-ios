import SwiftUI

struct SetupView: View {
    @AppStorage("bgSyncUploadPath") private var bgSyncUploadPath: String = ""
    
    @EnvironmentObject var app: AppModel
    
    // Stack enthält *vollständige Pfade*, "" = Root
    @State private var stack: [String] = [""]
    @State private var entries: [APIClient.FileEntry] = []
    @State private var loading = false
    @State private var loadError: String?
    @State private var showFolderPicker = false
    
    private var currentPath: String { stack.last ?? "" }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                
                // uswahl für bgSyncUploadPath
                Form {
                    Section("AutoSync Verzeichnis") {
                        HStack {
                            Text("Background Upload-Ziel")
                            Spacer()
                            Text(bgSyncUploadPath.isEmpty ? "nicht gesetzt" : bgSyncUploadPath)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        
                        Button("Upload-Ziel auswählen") {
                            showFolderPicker = true
                        }
                    }
                }
                .frame(maxHeight: 180)
                

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(stack.enumerated()), id: \.offset) { idx, path in
                            let title = path.isEmpty ? "Root" : (path as NSString).lastPathComponent
                            Button {
                                stack = Array(stack.prefix(idx + 1))
                                Task { await load() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder")
                                    Text(title)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 10)
                                .background(Color.gray.opacity(0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                content
                
                Button {
                    app.setTargetPath(currentPath)
                    
                    if bgSyncUploadPath.isEmpty {
                        bgSyncUploadPath = currentPath
                    }
                } label: {
                    Text("Diesen Ordner wählen")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding()
                .background(.thinMaterial)
            }
            .navigationTitle("Zielverzeichnis")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .task { await load() }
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
    }
    
    // MARK: - Inhalt
    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = loadError {
            VStack(spacing: 12) {
                Text(err).foregroundColor(.red)
                Button("Erneut laden") { Task { await load() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 36))
                    .foregroundColor(.secondary)
                Text("Keine Unterordner")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(entries, id: \.path) { dir in
                Button {
                    stack.append(dir.path)
                    Task { await load() }
                } label: {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dir.name).bold()
                            Text(dir.path)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
    
    // MARK: - Laden
    @MainActor
    private func load() async {
        loading = true
        loadError = nil
        defer { loading = false }
        
        do {
            entries = try await app.client.listDirectories(path: currentPath)
        } catch {
            loadError = error.localizedDescription
            entries = []
        }
    }
}
