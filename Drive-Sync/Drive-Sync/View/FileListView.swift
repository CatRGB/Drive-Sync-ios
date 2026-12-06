import SwiftUI

struct FileListView: View {
    let entries: [APIClient.FileEntry]
    
    let onTap: (APIClient.FileEntry) -> Void
    let onRename: (APIClient.FileEntry) -> Void
    let onMove: (APIClient.FileEntry) -> Void
    let onShare: (APIClient.FileEntry) -> Void
    let onDelete: (APIClient.FileEntry) -> Void
    
    var body: some View {
        ForEach(entries, id: \.path) { e in
            FileRow(entry: e)
                .contentShape(Rectangle())
                .onTapGesture { onTap(e) }
                .contextMenu {
                    Button {
                        onRename(e)
                    } label: {
                        Label("Umbenennen", systemImage: "pencil")
                    }
                    
                    if !e.is_dir {
                        Button {
                            onMove(e)
                        } label: {
                            Label("Verschieben…", systemImage: "arrow.right.doc.on.clipboard")
                        }
                        
                        Button {
                            onShare(e)
                        } label: {
                            Label("Teilen", systemImage: "square.and.arrow.up")
                        }
                    }
                    
                    Button(role: .destructive) {
                        onDelete(e)
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                }
        }
    }
}
