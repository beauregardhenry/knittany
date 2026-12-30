import Foundation

/// A project with everything needed to knit from it on another device: the
/// pattern, the wearer's measurements, the original PDF and the photos.
/// Saved as a `.knittany` file.
public struct ProjectFile: Codable, Sendable {
    public struct Photo: Codable, Sendable, Equatable {
        public var name: String
        public var data: Data
    }

    public static let fileExtension = "knittany"
    /// Declared in both apps' Info.plist (App/project.yml).
    public static let typeIdentifier = "com.beauregardhenry.knittany.project"
    /// Raise this when an older app could no longer read the file correctly.
    public static let currentFormat = 1

    public var format = ProjectFile.currentFormat
    public var project: Project
    public var person: Person?
    public var entry: PatternEntry
    public var pattern: Pattern
    public var sourcePDF: Data?
    public var photos: [Photo]

    public func encoded() throws -> Data {
        // A property list holds the PDF and photos as they are; JSON would inflate them by a third.
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> ProjectFile {
        struct Header: Decodable { var format: Int }
        let decoder = PropertyListDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else {
            throw PatternError("this isn't a Knittany project file")
        }
        guard header.format <= currentFormat else {
            throw PatternError("it was made by a newer version of Knittany; update this one first")
        }
        let file = try decoder.decode(ProjectFile.self, from: data)
        guard file.project.patternID == file.entry.id else {
            throw PatternError("the project and pattern in the file don't match")
        }
        try file.pattern.validate()
        return file
    }

    /// "Sam's Raglan.knittany", without characters that can't be in a file name.
    public var fileName: String {
        let name = project.name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return "\(name.isEmpty ? "Project" : String(name.prefix(100))).\(Self.fileExtension)"
    }
}

/// What happened when a project file was added to a library.
public struct ReceivedProject: Sendable, Equatable {
    public var projectID: UUID
    /// The project was already here, and its pattern and fit were updated.
    public var updated: Bool
    /// The instructions have different steps than before, so earlier ticks may be on the wrong ones.
    public var checkTicks: Bool
}

extension LibraryStore {
    /// Packs a project to send to another device.
    public func projectFile(for id: UUID, in index: LibraryIndex) throws -> ProjectFile {
        guard let project = index.projects.first(where: { $0.id == id }),
              let entry = index.patterns.first(where: { $0.id == project.patternID })
        else { throw PatternError("the project or its pattern is missing") }
        var person = index.people.first { $0.id == project.personID }
        // Notes about the person aren't needed to knit, so they stay here.
        person?.notes = ""
        return ProjectFile(
            project: project, person: person, entry: entry, pattern: try pattern(entry.id),
            sourcePDF: entry.hasSourcePDF ? try Data(contentsOf: sourcePDFURL(entry.id)) : nil,
            photos: try photos(entry.id).map { .init(name: $0.lastPathComponent, data: try Data(contentsOf: $0)) }
        )
    }

    /// Adds a project file to this library. If the project is already here, its pattern and
    /// fit are updated, but the ticks, row count and notes made on this device are kept.
    public func receive(_ file: ProjectFile, into index: inout LibraryIndex) throws -> ReceivedProject {
        var updated = index
        var project = file.project
        let existing = index.projects.first { $0.id == project.id }
        var checkTicks = false

        if let existing {
            if let progress = existing.progress, progress != KnittingProgress() {
                project.progress = progress
                if !progress.done.isEmpty {
                    let before = try? existing.regrade(
                        pattern: pattern(existing.patternID), person: index.people.first { $0.id == existing.personID }
                    ).result.steps
                    let after = try? project.regrade(pattern: file.pattern, person: file.person).result.steps
                    // Numbers may change with the fit; the ticks only move if lines come or go.
                    checkTicks = before?.map(\.id) != after?.map(\.id)
                }
            }
            project.notes = Self.merge(notes: existing.notes, with: project.notes)
        }

        var entry = file.entry
        entry.hasSourcePDF = file.sourcePDF != nil
        let fm = FileManager.default
        try fm.createDirectory(at: folder(entry.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(file.pattern).write(to: patternURL(entry.id), options: .atomic)
        if let pdf = file.sourcePDF { try pdf.write(to: sourcePDFURL(entry.id), options: .atomic) }
        if !file.photos.isEmpty {
            try fm.createDirectory(at: photosFolder(entry.id), withIntermediateDirectories: true)
            for photo in file.photos {
                // Only a plain file name: a path in the file mustn't write outside the photos folder.
                let name = (photo.name as NSString).lastPathComponent
                guard !name.isEmpty, name != "/", !name.hasPrefix(".") else { continue }
                let url = photosFolder(entry.id).appendingPathComponent(name)
                if !fm.fileExists(atPath: url.path) { try photo.data.write(to: url, options: .atomic) }
            }
        }

        if let person = file.person { Self.put(person, in: &updated.people) }
        Self.put(entry, in: &updated.patterns)
        Self.put(project, in: &updated.projects)
        try save(updated)
        index = updated
        return ReceivedProject(projectID: project.id, updated: existing != nil, checkTicks: checkTicks)
    }

    /// Removes a project, along with its pattern and person if nothing else here uses them.
    /// For the iPhone app, where they only arrive as part of a project.
    public func removeReceivedProject(_ id: UUID, from index: inout LibraryIndex) throws {
        guard let project = index.projects.first(where: { $0.id == id }) else { return }
        var updated = index
        updated.projects.removeAll { $0.id == id }
        if !updated.projects.contains(where: { $0.personID == project.personID }) {
            updated.people.removeAll { $0.id == project.personID }
        }
        let patternUnused = !updated.projects.contains { $0.patternID == project.patternID }
        if patternUnused { updated.patterns.removeAll { $0.id == project.patternID } }
        try save(updated)
        index = updated
        if patternUnused { try? FileManager.default.removeItem(at: folder(project.patternID)) }
    }

    private static func put<T: Identifiable>(_ item: T, in items: inout [T]) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item } else { items.append(item) }
    }

    /// Keeps both sets of notes unless one already includes the other.
    static func merge(notes mine: String, with theirs: String) -> String {
        if theirs.isEmpty || mine.contains(theirs) { return mine }
        if mine.isEmpty || theirs.contains(mine) { return theirs }
        return mine + "\n\n" + theirs
    }
}
