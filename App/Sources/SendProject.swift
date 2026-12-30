import AppKit
import KnitCore
import UniformTypeIdentifiers

/// Gets a project onto an iPhone or iPad, as a project file.
extension LibraryModel {
    /// Opens the AirDrop window with the project in it.
    func airDrop(_ id: UUID) {
        do {
            let file = try projectFile(id)
            // A folder of its own, so AirDrop shows the project's plain name.
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Send-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.fileName)
            try file.encoded().write(to: url, options: .atomic)
            guard let airDrop = NSSharingService(named: .sendViaAirDrop), airDrop.canPerform(withItems: [url]) else {
                errorMessage = "AirDrop isn't available on this Mac. Turn on Wi-Fi and Bluetooth, or choose Save Project File and put it in iCloud Drive."
                return
            }
            airDrop.perform(withItems: [url])
        } catch {
            errorMessage = "Couldn't prepare the project: \(error)"
        }
    }

    /// For sending some other way, such as iCloud Drive or email.
    func saveProjectFile(_ id: UUID) {
        do {
            let file = try projectFile(id)
            let panel = NSSavePanel()
            panel.nameFieldStringValue = file.fileName
            if let type = UTType(ProjectFile.typeIdentifier) { panel.allowedContentTypes = [type] }
            panel.message = "Includes the pattern and the wearer's measurements."
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try file.encoded().write(to: url, options: .atomic)
        } catch {
            errorMessage = "Couldn't save the project file: \(error)"
        }
    }

    private func projectFile(_ id: UUID) throws -> ProjectFile {
        try store.projectFile(for: id, in: index)
    }
}
