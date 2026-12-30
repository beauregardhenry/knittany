import Foundation
import KnitCore
import Observation

/// The projects on this iPhone or iPad, saved after each change. They arrive as
/// project files from the Mac app, already fitted; here they're only knitted from.
@MainActor
@Observable
final class MobileModel {
    struct Message: Equatable {
        var title: String
        var text: String
    }

    let store: LibraryStore
    private(set) var index = LibraryIndex()
    var selection: UUID?
    var message: Message?
    /// If the library couldn't be read, nothing is saved over it.
    private var readable = true
    /// Bumped when photos change, since they live in the pattern's folder rather than the index.
    private var photoRevision = 0

    /// `KNITTANY_LIBRARY` points the app at another folder, for testing.
    static var defaultStore: LibraryStore {
        let path = ProcessInfo.processInfo.environment["KNITTANY_LIBRARY"]
        return LibraryStore(root: path.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? LibraryStore.defaultRoot)
    }

    init(store: LibraryStore = MobileModel.defaultStore) {
        self.store = store
        do {
            index = try store.load()
        } catch {
            readable = false
            message = Message(title: "Couldn't Read Your Projects", text: "Nothing has been changed or deleted. \(error)")
        }
    }

    var projects: [Project] { index.projects.sorted { $0.createdAt > $1.createdAt } }
    func project(_ id: UUID) -> Project? { index.projects.first { $0.id == id } }
    func person(_ id: UUID?) -> Person? { index.people.first { $0.id == id } }
    func entry(_ id: UUID) -> PatternEntry? { index.patterns.first { $0.id == id } }
    func sourcePDF(_ id: UUID) -> URL? { entry(id)?.hasSourcePDF == true ? store.sourcePDFURL(id) : nil }

    func update(_ project: Project) {
        guard readable, let i = index.projects.firstIndex(where: { $0.id == project.id }), index.projects[i] != project else { return }
        index.projects[i] = project
        do {
            try store.save(index)
        } catch {
            message = Message(title: "Couldn't Save", text: "\(error)")
        }
    }

    /// Adds a project file opened from AirDrop, Files or Mail.
    func receive(_ url: URL) {
        guard readable else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // A message about an earlier file isn't about this one.
        message = nil
        do {
            let received = try store.receive(ProjectFile.decode(Data(contentsOf: url)), into: &index)
            photoRevision += 1
            selection = received.projectID
            // iOS leaves a copy of each file it opens in the app's Inbox.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
            if received.checkTicks {
                message = Message(
                    title: "Check Your Place",
                    text: "The updated pattern has different steps, so some of your ticks may now be on the wrong ones."
                )
            } else if received.updated {
                message = Message(title: "Project Updated", text: "Your ticks, row count and notes were kept.")
            }
        } catch {
            message = Message(title: "Couldn't Open the Project", text: "\(url.lastPathComponent): \(error)")
        }
    }

    func delete(_ id: UUID) {
        guard readable else { return }
        do {
            try store.removeReceivedProject(id, from: &index)
            if selection == id { selection = nil }
        } catch {
            message = Message(title: "Couldn't Delete", text: "\(error)")
        }
    }

    // MARK: Photos

    func photos(_ id: UUID) -> [URL] {
        _ = photoRevision
        return store.photos(id)
    }

    func addPhoto(_ data: Data, fileExtension: String, to id: UUID) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Photo.\(fileExtension)")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try data.write(to: file, options: .atomic)
            try store.addPhotos([file], to: id)
        } catch {
            message = Message(title: "Couldn't Add the Photo", text: "\(error)")
        }
        photoRevision += 1
    }

    func removePhoto(_ url: URL) {
        do {
            try store.removePhoto(url)
        } catch {
            message = Message(title: "Couldn't Remove the Photo", text: "\(error)")
        }
        photoRevision += 1
    }
}
