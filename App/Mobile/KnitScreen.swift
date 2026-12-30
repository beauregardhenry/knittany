import KnitCore
import SwiftUI

/// The instructions to tick off, with a row counter big enough to hit without
/// looking up from the needles. The screen stays on while this is showing.
struct KnitScreen: View {
    let result: GradeResult
    @Binding var progress: KnittingProgress
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmingReset = false

    var body: some View {
        let steps = result.steps
        let todo = steps.filter { !$0.heading }
        let next = todo.first { !progress.done.contains($0.id) }
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if !result.warnings.isEmpty { warnings }
                    ForEach(Array(result.sectionTitles.enumerated()), id: \.element) { i, title in
                        header(title, colour: Yarn.colour(i))
                        ForEach(steps.filter { $0.section == title }) { step in
                            row(step, isNext: step.id == next?.id).id(step.id)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                summary(done: todo.filter { progress.done.contains($0.id) }.count, of: todo.count, finished: next == nil) {
                    if let next { withAnimation { scroller.scrollTo(next.id, anchor: .center) } }
                }
            }
            .onAppear {
                // Pick up where the knitter left off.
                if !progress.done.isEmpty, let next { scroller.scrollTo(next.id, anchor: .center) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { counter }
        .onAppear { keepAwake(true) }
        .onDisappear { keepAwake(false) }
        .onChange(of: scenePhase) { if scenePhase == .active { keepAwake(true) } }
    }

    func keepAwake(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on }

    var warnings: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Check before knitting", systemImage: "exclamationmark.triangle.fill").font(.headline)
            ForEach(result.warnings, id: \.self) { Text("• \($0)").font(.callout) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
        .padding(.top, 12)
    }

    func header(_ title: String, colour: Color) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(colour).frame(width: 5, height: 22)
            Text(title).font(.title3.bold())
        }
        .padding(.top, 20)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    func row(_ step: KnittingStep, isNext: Bool) -> some View {
        if step.heading {
            Text(step.text).font(.headline).padding(.top, 10).padding(.horizontal, 8)
        } else {
            let done = progress.done.contains(step.id)
            Button {
                if done { progress.done.remove(step.id) } else { progress.done.insert(step.id) }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(done ? Yarn.leaf : .secondary)
                    Text(step.text)
                        .foregroundStyle(done ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 10)
                .background(isNext ? Yarn.pink.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(done ? .isSelected : [])
            .accessibilityHint(done ? "Marks this step as not done" : "Marks this step as done")
        }
    }

    func summary(done: Int, of total: Int, finished: Bool, jump: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
                Text("\(done) of \(total) steps done").font(.footnote).foregroundStyle(.secondary)
            }
            .tint(Yarn.pink)
            Button("Next Step", systemImage: "arrow.down.to.line", action: jump)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .disabled(finished)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    var counter: some View {
        HStack(spacing: 12) {
            Button { progress.counter = max(0, progress.counter - 1) } label: {
                Image(systemName: "minus").font(.title2.bold())
                    .frame(width: 60, height: 68)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 18))
            }
            .disabled(progress.counter == 0)
            .accessibilityLabel("Back one row")

            Menu {
                Button("Set Row to 0…", systemImage: "arrow.counterclockwise") { confirmingReset = true }
            } label: {
                VStack(spacing: 0) {
                    Text("ROW").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text("\(progress.counter)")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .frame(minWidth: 76)
            }
            .accessibilityLabel("Row \(progress.counter)")

            Button { progress.counter += 1 } label: {
                Label("Next Row", systemImage: "plus")
                    .font(.title3.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Yarn.ink(on: Yarn.pink))
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .background(Yarn.pink, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 760)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .sensoryFeedback(trigger: progress.counter) { old, new in new > old ? .increase : .decrease }
        .alert("Set the row counter to 0?", isPresented: $confirmingReset) {
            Button("Set to 0", role: .destructive) { progress.counter = 0 }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's at row \(progress.counter) now. Your ticked steps stay as they are.")
        }
    }
}
