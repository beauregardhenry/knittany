import KnitCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let knittanyProject = UTType(exportedAs: ProjectFile.typeIdentifier)
}

/// The projects on this device: a list on iPhone, a sidebar on iPad.
struct ProjectList: View {
    @Environment(MobileModel.self) private var model
    @State private var opening = false
    @State private var deleting: Project?

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Group {
                if model.projects.isEmpty {
                    NoProjects { opening = true }
                } else {
                    List(selection: $model.selection) {
                        ForEach(Array(model.projects.enumerated()), id: \.element.id) { i, project in
                            ProjectRow(project: project, colour: Yarn.colour(i))
                                .tag(project.id)
                                .swipeActions {
                                    Button("Delete", systemImage: "trash") { deleting = project }.tint(.red)
                                }
                                .contextMenu {
                                    Button("Delete…", systemImage: "trash", role: .destructive) { deleting = project }
                                }
                        }
                    }
                    .contentMargins(.top, 16, for: .scrollContent)
                }
            }
            .navigationTitle("Knittany")
            .rainbowTop()
            .toolbar {
                Button("Open Project File", systemImage: "folder") { opening = true }
            }
        } detail: {
            NavigationStack {
                if let id = model.selection, let project = model.project(id) {
                    ProjectScreen(project: project).id(id)
                } else {
                    ContentUnavailableView("Choose a project", systemImage: "list.bullet.rectangle")
                }
            }
        }
        .fileImporter(isPresented: $opening, allowedContentTypes: [.knittanyProject]) { result in
            if case .success(let url) = result { model.receive(url) }
        }
        .alert(
            "Delete \(deleting?.name ?? "")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { project in
            Button("Delete", role: .destructive) { model.delete(project.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its ticks, row count, notes and photos on this device are lost. The project on your Mac isn't touched.")
        }
        .alert(
            model.message?.title ?? "",
            isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } }), presenting: model.message
        ) { _ in
            Button("OK") {}
        } message: { Text($0.text) }
    }
}

struct ProjectRow: View {
    @Environment(MobileModel.self) private var model
    let project: Project
    let colour: Color

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(colour).frame(width: 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(project.name).font(.headline)
                Text([model.entry(project.patternID)?.name, model.person(project.personID).map { "for \($0.name)" }]
                    .compactMap { $0 }.joined(separator: " "))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let progress = project.progress, progress != KnittingProgress() {
                    Text("\(progress.done.count) \(progress.done.count == 1 ? "step" : "steps") done · row \(progress.counter)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

/// The first thing a knitter sees: how to get a project here.
struct NoProjects: View {
    let open: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                StitchBand(stitchWidth: 26, rows: 3)
                Text("Send a project from your Mac")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 14) {
                    step(1, "Open the project in Knittany on your Mac.")
                    step(2, "Choose Send to iPhone, then AirDrop.")
                    step(3, "Pick this device, and accept the file here.")
                }
                Button("Open a Project File", systemImage: "folder", action: open)
                    .buttonStyle(YarnButtonStyle(colour: Yarn.pink))
                    .padding(.top, 6)
            }
            .frame(maxWidth: 440)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    func step(_ n: Int, _ text: String) -> some View {
        let colour = Yarn.colour(n - 1)
        return HStack(spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(Yarn.ink(on: colour))
                .frame(width: 32, height: 32).background(colour, in: Circle())
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
