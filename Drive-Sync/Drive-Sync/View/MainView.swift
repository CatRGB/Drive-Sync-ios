//
//  ContentView.swift
//  Drive-Sync
//
//  Created by Josi Salehi on 10.09.25.
//

import SwiftUI
import PhotosUI

struct MainView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var pictureSync: PictureSync
    
    @State private var entries: [APIClient.FileEntry] = []
    @State private var loading = false
    
    @State private var errorMessage: String?
    @State private var isOnline = false
    
    @State private var lastSync: Date?
    @State private var searchText = ""
    
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    
    @State private var selectedEntry: APIClient.FileEntry?
    @State private var showFileActions = false
    
    @State private var previewURL: URL?
    @State private var showQuickLook = false
    
    // Teilen
    @State private var shareURL: URL?
    @State private var showShareSheet = false
    
    // Rename
    @State private var showRenameSheet = false
    @State private var renameBase = ""
    @State private var renameExt: String? = nil
    @State private var renameOldName = ""
    
    
    // Move
    @State private var moveSource: APIClient.FileEntry? = nil
    
    // Path
    @State private var subPath: [String] = [""]   // "" = Root innerhalb des Zielpfads
    
    // Settings
    @State private var showSettings = false
    
    @State private var sortMode: SortMode = .name
    @State private var sortAscending = true
    
    enum SortMode: String, CaseIterable, Identifiable {
        case name = "Name"
        case size = "Größe"
        case date = "Datum"
        case type = "Art"
        
        var id: String { rawValue }
    }
    
    
    private var path: String { app.targetPath ?? "" }
    private var currentPath: String {
        let base = app.targetPath ?? ""
        let rel = subPath.joined(separator: "/").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        if base.isEmpty { return rel }                 // theoretisch
        if rel.isEmpty { return base }                // nur Zielordner
        return base + "/" + rel                       // Ziel + Unterordner
    }
    
    // PING
    @AppStorage("pingInterval") private var pingInterval: Double = 30
    @State private var statusPingTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    
    @MainActor
    private func startStatusPing() async {
        statusPingTask?.cancel()
        let interval = max(5, pingInterval)
        statusPingTask = Task.detached { [weak app] in
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let ok = (try? await app?.client.checkHealth()) ?? false
                await MainActor.run { isOnline = ok }
                try? await clock.sleep(for: .seconds(interval))
            }
        }
    }
    
    @ViewBuilder
    private var newFolderSheet: some View {
        NavigationStack {
            Form {
                Section("Neuer Ordner") {
                    TextField("Ordnername", text: $newFolderName)
                        .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle("Ordner anlegen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        showNewFolder = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Anlegen") {
                        let clean = newFolderName.trimmingCharacters(in: .whitespaces)
                        let prefix = currentPath.isEmpty ? "" : currentPath + "/"
                        let target = prefix + clean
                        
                        Task {
                            do {
                                try await app.client.createDirectory(path: target)
                                await MainActor.run {
                                    newFolderName = ""
                                    showNewFolder = false    // Sheet schließen
                                }
                                await load()                 // Liste neu laden
                            } catch {
                                let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                                await MainActor.run {
                                    errorMessage = msg       // gut sichtbare, präzise Fehlermeldung
                                }
                            }
                        }
                    }
                    .disabled(newFolderName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack (spacing: 0) {
                statusRow
                    .padding(.horizontal)
                    .padding(.bottom, 0)
                
                List {
                    if let errorMessage {
                        Text(errorMessage).foregroundColor(.red)
                    }
                    
                    FileListView(
                        entries: filtered(sorted(entries)),
                        onTap: { e in
                            if e.is_dir { openFolder(e) } else { previewFile(e) }
                        },
                        onRename: startRename,
                        onMove: startMove,
                        onShare: shareFile,
                        onDelete: deleteEntry
                    )
                }
                .listStyle(.insetGrouped)
            }
            .highPriorityGesture(
                DragGesture(minimumDistance: 25)
                    .onEnded { value in
                        let startedNearLeftEdge = value.startLocation.x < 35
                        let swipedRight = value.translation.width > 80
                        let mostlyHorizontal = abs(value.translation.width) > abs(value.translation.height)

                        if startedNearLeftEdge && swipedRight && mostlyHorizontal {
                            goBackFolder()
                        }
                    }
            )
            .navigationTitle("Home")
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await reloadAndSync() }
                } label: {
                    Label("Jetzt synchronisieren", systemImage: "clock.arrow.circlepath")
                }
            }
        }
        .refreshable {
            await reloadAndSync()
        }
        .searchable(text: $searchText, prompt: "Suchen…")
        .task {
            lastSync = app.loadLastSync(for: path)
            await load()
            await startStatusPing()
        }
        .onChange(of: app.targetPath) { _ in
            lastSync = app.loadLastSync(for: path)
            Task { await load() }
        }
        .overlay(alignment: .bottomTrailing) {
            // FAB-Menü
            Menu {
                Button { Task { await app.logout() } } label: {
                    Label("Logout", systemImage: "door.right.hand.open")
                }
                Button { app.setTargetPath(nil) } label: {
                    Label("Ziel ändern", systemImage: "folder.badge.gearshape")
                }
                Button { showNewFolder = true } label: {
                    Label("Ordner erstellen", systemImage: "folder.fill.badge.plus")
                }
                Button {
                    Task {
                        
                        await app.backgroundPhotoSync.runOnce()
                        await load()
                    }
                } label: {
                    Label("Hintergrund-Sync jetzt", systemImage: "arrow.triangle.2.circlepath.camera")
                }
                .disabled(currentPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                
                Menu {
                    Picker("Sortieren nach", selection: $sortMode) {
                        ForEach(SortMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    Button {
                        sortAscending.toggle()
                    } label: {
                        Label(sortAscending ? "Aufsteigend" : "Absteigend",
                              systemImage: sortAscending ? "arrow.up" : "arrow.down")
                    }
                } label: {
                    Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
                
                Button {
                    showSettings = true
                } label: {
                    Label("Einstellungen", systemImage: "gearshape.fill")
                }
                
            } label: {
                Image(systemName: "circle.hexagonpath.fill")
                    .font(.title.weight(.semibold))
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .clipShape(Circle())
                    .shadow(radius: 4, x: 0, y: 4)
                    .padding()
            }
        }
        .overlay {
            // Lade-Overlay
            if loading || pictureSync.isUploading {
                VStack(spacing: 8) {
                    if pictureSync.isUploading {
                        ProgressView(value: pictureSync.progress).controlSize(.large)
                        Text("Medien werden hochgeladen ...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ProgressView().controlSize(.large)
                    }
                }
                .padding()
                .background(.ultraThinMaterial)
                .cornerRadius(12)
            }
        }
        
        // Alles was “global” ist, kommt NACH dem NavigationStack:
        .sheet(isPresented: $showNewFolder) { newFolderSheet }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showQuickLook, onDismiss: { previewURL = nil }) {
            if let url = previewURL { QuickLookPreview(url: url) }
        }
        .sheet(isPresented: $showShareSheet, onDismiss: { shareURL = nil }) {
            if let url = shareURL { ShareSheet(items: [url]) }
        }
        .sheet(isPresented: $showRenameSheet, onDismiss: {
            renameBase = ""
            renameExt = nil
            renameOldName = ""
        }) {
            NavigationStack {
                Form {
                    Section("Neuer Name") {
                        HStack(spacing: 8) {
                            TextField(renameOldNameWithoutExtPlaceholder, text: $renameBase)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                            
                            if let ext = renameExt {
                                Text(".\(ext)")
                                    .foregroundStyle(.secondary)
                                    .monospaced()
                            }
                        }
                    }
                }
                .navigationTitle("Umbenennen")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { showRenameSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sichern") {
                            guard let entry = selectedEntry else { return }
                            
                            // wenn User nix tippt => nimm alten Basisnamen
                            let oldBase = URL(fileURLWithPath: entry.name).deletingPathExtension().lastPathComponent
                            let base = renameBase.trimmingCharacters(in: .whitespacesAndNewlines)
                            let finalBase = base.isEmpty ? oldBase : base
                            
                            let finalName: String
                            if entry.is_dir {
                                finalName = finalBase
                            } else if let ext = renameExt, !ext.isEmpty {
                                finalName = "\(finalBase).\(ext)"   // Endung bleibt fix
                            } else {
                                finalName = finalBase
                            }
                            
                            let newPath = buildRenamedPath(oldPath: entry.path, newName: finalName)
                            
                            Task {
                                do {
                                    try await app.client.moveFile(from: entry.path, to: newPath)
                                    await load()
                                    selectedEntry = nil
                                    showRenameSheet = false
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        }
                        // optional: deaktivieren, wenn nur Leerzeichen
                        .disabled(renameBase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  && (selectedEntry?.is_dir ?? false))
                    }
                }
            }
        }
        .sheet(item: $moveSource, onDismiss: { moveSource = nil }) { src in
            MoveTargetPicker(source: src) { Task { await load() } }
        }
    }
    
    private func reloadAndSync() async {
        await MainActor.run { app.syncStart("Synchronisiere..") }
        
        do {
            await syncNow()
            app.currentUploadPath = currentPath
            await app.backgroundPhotoSync.runOnce()
            await MainActor.run { app.syncDone() }
        } catch {
            await MainActor.run { app.syncFaild(error.localizedDescription) }
        }
    }
    
    private func syncNow() async {
        do {
            let data = try await app.client.list(path: currentPath)
            entries = data
            let now = Date()
            lastSync = now
            app.saveLastSync(now, for: currentPath)
        } catch {
            errorMessage = error.localizedDescription
            entries = []
        }
    }
    
    // MARK: - Header / Status
    // MARK: - Header / Status
    private var statusRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            
            // Chips (Speicher, Server, Letzter Sync)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(icon: "externaldrive.fill",
                         title: "Speicher",
                         value: app.targetPath ?? "/")
                    .lineLimit(1)
                    .frame(maxWidth: 220, alignment: .leading)
                    
                    chip(icon: isOnline ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                         title: "Server Status",
                         value: isOnline ? "Online" : "Offline",
                         tint: isOnline ? .green : .orange)
                    
                    chip(icon: "clock.fill",
                         title: "Letzter Sync",
                         value: lastSync.map { relativeDate($0) } ?? "–")
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
            
            // Breadcrumb
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button {
                        subPath = [""]
                        Task { await load() }
                    } label: {
                        Label("Root", systemImage: "folder")
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(Color.gray.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    
                    ForEach(Array(subPath.enumerated()), id: \.offset) { index, comp in
                        if !comp.isEmpty {
                            Button {
                                subPath = Array(subPath.prefix(index + 1))
                                Task { await load() }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(comp)
                                        .foregroundColor(.primary)
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 8)
                                .background(Color.gray.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
            
            if case .idle = app.syncStatus.phase {
                EmptyView()
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        ProgressView(value: app.syncStatus.progress)
                            .progressViewStyle(.linear)
                        
                        Text(app.syncStatus.title)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    
                    if case .error(let msg) = app.syncStatus.phase {
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
    
    private func chip(icon: String, title: String, value: String, tint: Color = .blue) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundColor(.secondary)
                Text(value).font(.subheadline).bold()
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Color.gray.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    
    // MARK: - Daten laden
    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        
        do {
            isOnline = (try? await app.client.checkHealth()) ?? false
            entries = try await app.client.list(path: currentPath)
            let now = Date()
            lastSync = now
            app.saveLastSync(now, for:  currentPath)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            entries = []
        }
    }
    
    // MARK: - Helpers
    private var renameOldNameWithoutExtPlaceholder: String {
        let name = renameOldName
        let url = URL(fileURLWithPath: name)
        let base = url.deletingPathExtension().lastPathComponent
        return base.isEmpty ? "Neuer Name" : base
    }
    
    
    private func sorted(_ items: [APIClient.FileEntry]) -> [APIClient.FileEntry] {
        items.sorted { a, b in
            if a.is_dir != b.is_dir {
                return a.is_dir && !b.is_dir
            }

            let result: Bool

            switch sortMode {
            case .name:
                result = a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .size:
                result = (a.size ?? 0) < (b.size ?? 0)
            case .date:
                result = (a.mtime ?? "") < (b.mtime ?? "")
            case .type:
                let aType = a.is_dir ? "Ordner" : ((a.name as NSString).pathExtension.lowercased())
                let bType = b.is_dir ? "Ordner" : ((b.name as NSString).pathExtension.lowercased())
                result = aType.localizedStandardCompare(bType) == .orderedAscending
            }

            return sortAscending ? result : !result
        }
    }
    
    private func filtered(_ items: [APIClient.FileEntry]) -> [APIClient.FileEntry] {
        guard !searchText.isEmpty else { return items }
        return items.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            $0.path.localizedCaseInsensitiveContains(searchText)
        }
    }
    private func relativeDate(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 5 { return "gerade eben" }
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .full
        return fmt.localizedString(for: date, relativeTo: Date())
    }
    private let dtf: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short; f.timeStyle = .short; return f
    }()
    
    private func buildRenamedPath(oldPath: String, newName: String) -> String {
        // Alles vor dem letzten "/" ist der Parent
        guard let idx = oldPath.lastIndex(of: "/") else {
            // lag direkt im Root
            return newName
        }
        let parent = String(oldPath[..<idx])
        return parent.isEmpty ? newName : parent + "/" + newName
    }
    
    private func openFolder(_ e: APIClient.FileEntry) {
        subPath.append(e.name)
        Task { await load() }
    }
    
    private func previewFile(_ e: APIClient.FileEntry) {
        Task {
            do {
                previewURL = try await app.client.downloadFile(path: e.path)
                showQuickLook = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    
    private func deleteEntry(_ e: APIClient.FileEntry) {
        Task {
            try? await app.client.delete(path: e.path)
            await load()
        }
    }
    
    private func startRename(_ e: APIClient.FileEntry) {
        selectedEntry = e
        renameOldName = e.name
        
        if e.is_dir {
            renameBase = ""
            renameExt = nil
        } else {
            let url = URL(fileURLWithPath: e.name)
            let ext = url.pathExtension
            let base = url.deletingPathExtension().lastPathComponent
            
            renameBase = ""
            renameExt = ext.isEmpty ? nil : ext
        }
        
        showRenameSheet = true
    }
    
    private func startMove(_ e: APIClient.FileEntry) {
        moveSource = e
    }
    
    private func shareFile(_ e: APIClient.FileEntry) {
        Task {
            shareURL = try? await app.client.downloadFile(path: e.path)
            showShareSheet = true
        }
    }
    
    // MARK: - goBackFolder
    private func goBackFolder() {
        guard subPath.count > 1 else { return }

        subPath.removeLast()

        Task {
            await load()
        }
    }
}

// MARK: - FileRow
struct FileRow: View {
    let entry: APIClient.FileEntry
    var body: some View {
        HStack {
            Image(systemName: entry.is_dir ? "folder.fill" : "doc.fill")
                .foregroundColor(entry.is_dir ? .accentColor : .primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).bold()
                Text(entry.path).font(.footnote).foregroundColor(.secondary)
            }
            Spacer()
            if let size = entry.size {
                Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
    }
}


