import ImageIO
import KnitCore
import PhotosUI
import SwiftUI

/// Notes on this project, the notes that came with the pattern, and photos.
struct NotesScreen: View {
    @Environment(MobileModel.self) private var model
    let project: Project
    @State private var picked: [PhotosPickerItem] = []
    @State private var viewing: Photo?
    @State private var removing: Photo?

    struct Photo: Identifiable {
        var url: URL
        var id: URL { url }
    }

    var body: some View {
        Form {
            Section("Project notes") {
                TextField("Needle changes, yarn, anything to remember", text: Binding(
                    get: { project.notes },
                    set: {
                        var p = project
                        p.notes = $0
                        model.update(p)
                    }
                ), axis: .vertical)
                .lineLimit(5...)
            }
            if let notes = model.entry(project.patternID)?.notes, !notes.isEmpty {
                Section("Pattern notes from your Mac") { Text(notes).textSelection(.enabled) }
            }
            Section("Photos") {
                let photos = model.photos(project.patternID).map(Photo.init)
                if !photos.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(photos) { photo in
                            Button { viewing = photo } label: { PhotoSquare(url: photo.url) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Photo")
                                .contextMenu {
                                    Button("Remove Photo…", systemImage: "trash", role: .destructive) { removing = photo }
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }
                PhotosPicker(selection: $picked, matching: .images) {
                    Label("Add Photos", systemImage: "photo.badge.plus")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: picked) { add() }
        .sheet(item: $viewing) { PhotoViewer(url: $0.url) }
        .alert(
            "Remove this photo?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing
        ) { photo in
            Button("Remove", role: .destructive) { model.removePhoto(photo.url) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It's removed from Knittany on this device.")
        }
    }

    func add() {
        let items = picked
        guard !items.isEmpty else { return }
        picked = []
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    model.message = .init(title: "Couldn't Add a Photo", text: "It may still be downloading from iCloud. Try again in a moment.")
                    continue
                }
                let type = item.supportedContentTypes.first { $0.conforms(to: .image) }
                model.addPhoto(data, fileExtension: type?.preferredFilenameExtension ?? "jpg", to: project.patternID)
            }
        }
    }
}

/// Loads a photo no bigger than it's shown, so large camera photos stay quick.
struct LoadedPhoto<Content: View>: View {
    let url: URL
    let maxPixels: Int
    @ViewBuilder let content: (Image) -> Content
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                content(Image(decorative: image, scale: 1))
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            image = await Self.load(url, maxPixels: maxPixels)
            failed = image == nil
        }
    }

    nonisolated static func load(_ url: URL, maxPixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }
}

struct PhotoSquare: View {
    let url: URL

    var body: some View {
        Color.secondary.opacity(0.1)
            .aspectRatio(1, contentMode: .fit)
            .overlay { LoadedPhoto(url: url, maxPixels: 600) { $0.resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }
}

struct PhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL

    var body: some View {
        NavigationStack {
            LoadedPhoto(url: url, maxPixels: 2400) { $0.resizable().scaledToFit() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
