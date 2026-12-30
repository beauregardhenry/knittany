import Foundation

/// One line of the regraded instructions, to tick off while knitting.
public struct KnittingStep: Identifiable, Sendable, Equatable {
    /// The key progress is saved under.
    public var id: String
    public var section: String
    public var text: String
    /// A sub-heading, which isn't ticked off.
    public var heading: Bool
}

extension GradeResult {
    /// The instructions line by line, in knitting order.
    public var steps: [KnittingStep] {
        sections.flatMap { section in
            section.lines.enumerated().map { i, line in
                let heading = line.hasPrefix("## ")
                return KnittingStep(
                    id: KnittingProgress.key(section: section.title, line: i), section: section.title,
                    text: heading ? String(line.dropFirst(3)) : line, heading: heading
                )
            }
        }
    }

    /// Section titles in order, without repeats.
    public var sectionTitles: [String] {
        var seen = Set<String>()
        return sections.map(\.title).filter { seen.insert($0).inserted }
    }
}
