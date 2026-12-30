import KnitCore
import KnitRender
import SwiftUI

/// One project: the checklist to knit from, its charts, the whole pattern, and notes.
struct ProjectScreen: View {
    @Environment(MobileModel.self) private var model
    let project: Project
    @State private var tab = Tab.knit
    @State private var output: Output?
    @State private var problem: String?

    enum Tab: String, CaseIterable {
        case knit = "Knit", charts = "Charts", pattern = "Pattern", notes = "Notes"
    }

    struct Output: Sendable {
        var result: GradeResult
        var pdf: Data
        /// The schematic and charts alone; nil if the pattern has none.
        var charts: Data?
    }

    /// Everything the regraded pattern depends on; ticks and notes don't change it.
    var inputs: Project {
        var p = project
        p.progress = nil
        p.notes = ""
        return p
    }

    var tabs: [Tab] { Tab.allCases.filter { $0 != .charts || output?.charts != nil } }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $tab) {
                ForEach(tabs, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .rainbowTop()
        .task(id: inputs) { await regrade() }
    }

    @ViewBuilder
    var content: some View {
        if tab == .notes {
            NotesScreen(project: project)
        } else if let problem {
            ContentUnavailableView("Couldn't work out the pattern", systemImage: "ruler", description: Text(problem))
        } else if let output {
            switch tab {
            case .charts: PDFScreen(data: output.charts ?? output.pdf)
            case .pattern: PDFScreen(data: output.pdf)
            default:
                KnitScreen(result: output.result, progress: Binding(
                    get: { project.progress ?? KnittingProgress() },
                    set: {
                        var p = project
                        p.progress = $0
                        model.update(p)
                    }
                ))
            }
        } else {
            ProgressView()
        }
    }

    func regrade() async {
        do {
            let pattern = try model.store.pattern(project.patternID)
            output = try await Self.output(
                project: project, pattern: pattern, person: model.person(project.personID), sourcePDF: model.sourcePDF(project.patternID)
            )
            problem = nil
        } catch {
            output = nil
            problem = "Send the project from your Mac again. (\(error))"
        }
    }

    /// Off the main thread, since a long pattern takes a moment to lay out.
    nonisolated static func output(project: Project, pattern: KnitCore.Pattern, person: Person?, sourcePDF: URL?) async throws -> Output {
        let (result, plan) = try project.regrade(pattern: pattern, person: person)
        var options = PDFExporter.Options(personName: person?.name, sourcePDF: sourcePDF)
        let pdf = try PDFExporter.export(result, plan: plan, options: options)
        options.chartsOnly = true
        let charts = PDFExporter.hasCharts(result, sourcePDF: sourcePDF) ? try PDFExporter.export(result, plan: plan, options: options) : nil
        return Output(result: result, pdf: pdf, charts: charts)
    }
}
