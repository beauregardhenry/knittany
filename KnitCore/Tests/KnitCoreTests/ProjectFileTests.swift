import Foundation
import PDFKit
import Testing
@testable import KnitCore
@testable import KnitRender

@Suite("Sending a project to another device")
struct ProjectFileTests {
    /// A Mac library with one project, and an empty one to send it to.
    struct Pair {
        var mac: LibraryStore, macIndex: LibraryIndex
        var phone: LibraryStore, phoneIndex = LibraryIndex()

        init() throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("send-\(UUID().uuidString)")
            mac = LibraryStore(root: base.appendingPathComponent("mac"))
            phone = LibraryStore(root: base.appendingPathComponent("phone"))
            macIndex = LibraryIndex()
            let json = try #require(Bundle.module.url(forResource: "Fixtures/test-sweater", withExtension: "json"))
            let pdf = base.appendingPathComponent("original.pdf")
            let photo = base.appendingPathComponent("front.jpg")
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try Data("pdf".utf8).write(to: pdf)
            try Data("photo".utf8).write(to: photo)
            let entry = try mac.importPattern(from: json, sourcePDF: pdf, into: &macIndex)
            try mac.addPhotos([photo], to: entry.id)
            let person = Person(name: "Wearer", measurements: [.chest: 90], notes: "Private")
            macIndex.people = [person]
            macIndex.projects = [Project(
                name: "Wearer's / Sweater", patternID: entry.id, personID: person.id,
                easeOverrides: [.chest: 8], finishedOverrides: [.bodyLength: 40], notes: "From the Mac"
            )]
            try mac.save(macIndex)
        }

        func packed() throws -> ProjectFile {
            try ProjectFile.decode(mac.projectFile(for: macIndex.projects[0].id, in: macIndex).encoded())
        }

        mutating func send() throws -> ReceivedProject {
            try phone.receive(packed(), into: &phoneIndex)
        }
    }

    @Test func arrivesComplete() throws {
        var pair = try Pair()
        let received = try pair.send()
        #expect(received == ReceivedProject(projectID: pair.macIndex.projects[0].id, updated: false, checkTicks: false))
        #expect(try pair.phone.load() == pair.phoneIndex)
        #expect(pair.phoneIndex.projects == pair.macIndex.projects)
        #expect(pair.phoneIndex.people[0].measurements == [.chest: 90])
        #expect(pair.phoneIndex.people[0].notes.isEmpty, "notes about the person stay on the Mac")

        let id = pair.macIndex.patterns[0].id
        #expect(try Data(contentsOf: pair.phone.sourcePDFURL(id)) == Data("pdf".utf8))
        #expect(pair.phone.photos(id).map(\.lastPathComponent) == ["001 front.jpg"])

        // Both devices work out the same instructions.
        let mac = try pair.macIndex.projects[0].regrade(pattern: pair.mac.pattern(id), person: pair.macIndex.people[0])
        let phone = try pair.phoneIndex.projects[0].regrade(pattern: pair.phone.pattern(id), person: pair.phoneIndex.people[0])
        #expect(mac.result.steps == phone.result.steps && !mac.result.steps.isEmpty)
    }

    @Test func sendingAgainKeepsProgressMadeOnThePhone() throws {
        var pair = try Pair()
        _ = try pair.send()
        let progress = KnittingProgress(done: ["Body|0"], counter: 7)
        pair.phoneIndex.projects[0].progress = progress
        pair.phoneIndex.projects[0].notes = "From the Mac, and the phone"
        pair.macIndex.projects[0].finishedOverrides[.bodyLength] = 45
        pair.macIndex.projects[0].progress = KnittingProgress(done: [], counter: 2)

        let received = try pair.send()
        #expect(received.updated && !received.checkTicks)
        #expect(pair.phoneIndex.projects.count == 1 && pair.phoneIndex.patterns.count == 1 && pair.phoneIndex.people.count == 1)
        let project = pair.phoneIndex.projects[0]
        #expect(project.progress == progress)
        #expect(project.finishedOverrides[.bodyLength] == 45)
        #expect(project.notes == "From the Mac, and the phone")
        #expect(pair.phone.photos(project.patternID).count == 1)
    }

    @Test func warnsWhenTheStepsChange() throws {
        var pair = try Pair()
        _ = try pair.send()
        pair.phoneIndex.projects[0].progress = KnittingProgress(done: ["Body|0"], counter: 0)
        var pattern = try pair.mac.pattern(pair.macIndex.patterns[0].id)
        pattern.sections[0].lines.insert("A new first step.", at: 0)
        try pair.mac.replacePattern(pair.macIndex.patterns[0].id, with: pattern, in: &pair.macIndex)
        #expect(try pair.send().checkTicks)
    }

    @Test func differentNotesAreBothKept() {
        #expect(LibraryStore.merge(notes: "a", with: "") == "a")
        #expect(LibraryStore.merge(notes: "", with: "b") == "b")
        #expect(LibraryStore.merge(notes: "a", with: "b") == "a\n\nb")
    }

    @Test func removingTheLastProjectRemovesItsPattern() throws {
        var pair = try Pair()
        _ = try pair.send()
        var second = pair.phoneIndex.projects[0]
        second.id = UUID()
        pair.phoneIndex.projects.append(second)
        let patternID = second.patternID
        try pair.phone.removeReceivedProject(second.id, from: &pair.phoneIndex)
        #expect(pair.phoneIndex.patterns.count == 1 && pair.phoneIndex.people.count == 1)
        try pair.phone.removeReceivedProject(pair.phoneIndex.projects[0].id, from: &pair.phoneIndex)
        #expect(pair.phoneIndex == LibraryIndex())
        #expect(try pair.phone.load() == LibraryIndex())
        #expect(!FileManager.default.fileExists(atPath: pair.phone.patternURL(patternID).path))
    }

    @Test func refusesFilesItCannotRead() throws {
        #expect(throws: PatternError.self) { try ProjectFile.decode(Data("hello".utf8)) }
        var file = try Pair().packed()
        file.format = ProjectFile.currentFormat + 1
        #expect(throws: PatternError.self) { try ProjectFile.decode(file.encoded()) }
        file.format = 1
        file.project.patternID = UUID()
        #expect(throws: PatternError.self) { try ProjectFile.decode(file.encoded()) }
    }

    @Test func photoNamesCannotEscapeTheFolder() throws {
        var pair = try Pair()
        var file = try pair.packed()
        file.photos = [.init(name: "../../escaped.jpg", data: Data([1])), .init(name: "..", data: Data([1]))]
        _ = try pair.phone.receive(file, into: &pair.phoneIndex)
        #expect(pair.phone.photos(file.entry.id).map(\.lastPathComponent) == ["escaped.jpg"])
        #expect(!FileManager.default.fileExists(atPath: pair.phone.root.appendingPathComponent("patterns/escaped.jpg").path))
    }

    @Test func fileNamesAreSafe() throws {
        var file = try Pair().packed()
        #expect(file.fileName == "Wearer's - Sweater.knittany")
        file.project.name = " "
        #expect(file.fileName == "Project.knittany")
    }

    @Test func chartsOnlyLeavesOutTheInstructions() throws {
        var pair = try Pair()
        _ = try pair.send()
        let pattern = try pair.phone.pattern(pair.phoneIndex.patterns[0].id)
        var (result, plan) = try pair.phoneIndex.projects[0].regrade(pattern: pattern, person: pair.phoneIndex.people[0])
        #expect(PDFExporter.hasCharts(result, sourcePDF: nil))
        let charts = try #require(PDFDocument(data: PDFExporter.export(result, plan: plan, options: .init(chartsOnly: true))))
        #expect(charts.pageCount == 1 && charts.string?.contains("Schematic") == true)

        // A pattern with nothing but original pages to show.
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).pdf")
        try PDFExporter.export(result, plan: plan).write(to: source)
        result.pattern.schematic = []
        result.pattern.garment = nil
        result.pattern.shape = nil
        result.sourcePages = [SourcePage(title: "Chart", page: 1)]
        let pages = try #require(PDFDocument(data: PDFExporter.export(result, plan: plan, options: .init(sourcePDF: source, chartsOnly: true))))
        #expect(pages.pageCount == 1)
        #expect(!PDFExporter.hasCharts(result, sourcePDF: nil))
    }
}
