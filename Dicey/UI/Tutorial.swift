//
//  Tutorial.swift
//  Dicey
//
//  The tutorial's views: the welcome screen, the Learn page, the coach card
//  that guides a lesson, the ring that highlights the control to use, and the
//  one-time tips shown on each tab.
//

import SwiftUI
import TipKit

// MARK: - Coach card

/// Sits above the tab content while a lesson runs: what to do, and progress.
struct CoachCard: View {
    @Environment(AppModel.self) private var model
    @State private var collapsed = false
    @State private var finishedStep: Int?

    /// Steps change and complete independently, so both feed one trigger.
    private struct Progress: Equatable { let lesson: String; let step: Int; let done: Bool }

    var body: some View {
        if let active = model.lesson, let lesson = model.currentLesson, let step = model.currentStep {
            let done = step.isDone?(model, active) ?? false
            Group {
                if collapsed { pill(lesson, active) } else { card(lesson, active, step, done: done) }
            }
            .modifier(CoachBar())
            .onChange(of: Progress(lesson: active.id, step: active.step, done: done), initial: true) { _, progress in
                guard progress.done else { return }
                finishedStep = progress.step
                // A beat to see the tick before moving on.
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if model.lesson?.id == progress.lesson, model.lesson?.step == progress.step { model.advanceLesson() }
                }
            }
            .sensoryFeedback(.success, trigger: finishedStep)
            .animation(.snappy, value: active.step)
            .animation(.snappy, value: active.id)
        } else if let track = model.finishedTrack {
            trackDone(track).modifier(CoachBar())
        }
    }

    /// Shown when the last lesson of a track is done.
    private func trackDone(_ track: Lesson.Track) -> some View {
        let next = model.trackToTry(after: track)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.mint).font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text("That’s the end of \(track.rawValue)").font(.section).foregroundStyle(Theme.amber)
                    Text(next.map { "Carry on with \($0.rawValue), or explore on your own. Every lesson stays under the question mark." }
                         ?? "That’s every lesson. Replay any of them from the question mark at the top.")
                        .foregroundStyle(Theme.moon)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button("Done") { withAnimation(.snappy) { model.finishedTrack = nil } }
                    .buttonStyle(.bordered)
                Spacer()
                if let next {
                    Button("Carry on") { withAnimation(.snappy) { model.startTrack(next) } }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Theme.night)
                }
            }
            .tint(Theme.amber)
        }
        .padding(14)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 18))
        .sensoryFeedback(.success, trigger: track)
    }

    private func card(_ lesson: Lesson, _ active: ActiveLesson, _ step: LessonStep, done: Bool) -> some View {
        let isLast = active.step == lesson.steps.count - 1
        let next = model.lesson(after: lesson.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lesson.title).font(.section).foregroundStyle(Theme.amber)
                    Text(progressText(active, lesson))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.mist)
                }
                Spacer()
                Button("Make smaller", systemImage: "chevron.up") { withAnimation(.snappy) { collapsed = true } }
                    .labelStyle(.iconOnly)
                    .frame(width: 36, height: 36)
                skipMenu(next)
            }
            .foregroundStyle(Theme.mist)

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : step.isDone == nil ? "info.circle" : "hand.point.right")
                    .foregroundStyle(done ? Theme.mint : Theme.amber)
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
                Text(step.text)
                    .foregroundStyle(Theme.moon)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 10) {
                if active.step > 0 {
                    Button("Back") { model.stepBack() }
                        .buttonStyle(.bordered)
                }
                if let showMe = step.showMe, !done {
                    Button("Show me") { showMe(model, active) }
                        .buttonStyle(.bordered)
                }
                Spacer()
                if step.isDone == nil {
                    Button(isLast ? (next == nil ? "Finish" : "Next lesson") : "Next") { model.advanceLesson() }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Theme.night)
                } else if !done {
                    Text("Waiting for you").font(.footnote).foregroundStyle(Theme.mist)
                }
            }
            .tint(Theme.amber)

            if isLast, changesRoll(active) {
                Text("Finishing puts back the roll and matchup you had before the lesson.")
                    .font(.caption)
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(14)
        .background(Theme.dusk, in: RoundedRectangle(cornerRadius: 18))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18).fill(Theme.amber).frame(width: 4)
        }
    }

    /// Skip this lesson, or leave the tutorial altogether.
    private func skipMenu(_ next: Lesson?) -> some View {
        Menu {
            if let next {
                Button("Skip to “\(next.title)”", systemImage: "forward.end") {
                    withAnimation(.snappy) { model.skipLesson() }
                }
            }
            Button("End the tutorial", systemImage: "xmark") {
                withAnimation(.snappy) { model.endTutorial() }
            }
            Button("End it and turn off tips", systemImage: "lightbulb.slash") {
                withAnimation(.snappy) { model.endTutorial(hidingTips: true) }
            }
        } label: {
            Text("Skip")
                .font(.subheadline.bold())
                .foregroundStyle(Theme.cyan)
                .frame(minWidth: 44, minHeight: 36)
        }
        .accessibilityHint("Skips this lesson or ends the tutorial")
    }

    private func progressText(_ active: ActiveLesson, _ lesson: Lesson) -> String {
        let step = "\(active.step + 1) of \(lesson.steps.count)"
        guard let position = model.trackPosition, position.count > 1 else { return "Step " + step }
        return "Lesson \(position.index) of \(position.count), step " + step
    }

    private func pill(_ lesson: Lesson, _ active: ActiveLesson) -> some View {
        Button {
            withAnimation(.snappy) { collapsed = false }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "graduationcap.fill").foregroundStyle(Theme.amber)
                Text("\(lesson.title): step \(active.step + 1) of \(lesson.steps.count)").foregroundStyle(Theme.moon)
                Image(systemName: "chevron.down").foregroundStyle(Theme.mist)
            }
            .font(.subheadline.bold())
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Theme.dusk, in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .accessibilityHint("Shows the lesson's instructions")
    }

    private func changesRoll(_ active: ActiveLesson) -> Bool {
        active.stashedRoll != model.roll || active.stashedVersus.mode != model.versus.mode
    }
}

// MARK: - Highlighting and scrolling

extension View {
    /// Places the lesson guide under the navigation bar, pushing the screen's
    /// content down so it never covers the control a step points at.
    func coachInset(_ enabled: Bool = true) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            if enabled { CoachCard() }
        }
    }

    /// Lets lessons point at this control: it gets a pulsing ring while a
    /// step is about it, and coach scroll views bring it into view.
    func coachMark(_ mark: CoachMark) -> some View { modifier(CoachMarkModifier(mark: mark)) }
}

private struct CoachMarkModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let mark: CoachMark

    func body(content: Content) -> some View {
        content
            .id(mark)
            .overlay {
                if model.currentMark == mark {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.amber, lineWidth: 2.5)
                        .padding(-6)
                        .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.3]) { ring, opacity in
                            ring.opacity(opacity)
                        } animation: { _ in .easeInOut(duration: 0.9) }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// A scroll view that scrolls to whatever control the current lesson step marks.
struct CoachScrollView<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder var content: Content

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView { content }
                .task(id: model.currentMark) {
                    guard let mark = model.currentMark else { return }
                    // Let a tab or pane switch settle first.
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.snappy) { proxy.scrollTo(mark, anchor: .center) }
                }
        }
    }
}

// MARK: - Welcome and Learn

struct WelcomeSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Welcome to Dicey").font(.system(.largeTitle, weight: .heavy)).foregroundStyle(Theme.moon)
                    Text("Exact odds for any dice roll, and a workbench for designing your own. Where would you like to start?")
                        .foregroundStyle(Theme.mist)
                }
                ForEach(Lesson.Track.allCases) { track in
                    Button {
                        model.startTrack(track)
                    } label: {
                        TrackLabel(track: track, detail: "\(track.lessons.count) short lessons")
                    }
                }
                Button("Explore on my own") { model.hasSeenWelcome = true }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Theme.cyan)
                Text("You can start any lesson later with the question mark at the top of each tab.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mist)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .background(Theme.night)
        .presentationBackground(Theme.night)
        .interactiveDismissDisabled()
    }
}

struct LearnSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Lesson.Track.allCases) { track in
                    Section {
                        ForEach(track.lessons) { lesson in
                            Button {
                                model.startLesson(lesson)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: model.completedLessons.contains(lesson.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(model.completedLessons.contains(lesson.id) ? Theme.mint : Theme.haze)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(lesson.title).font(.headline).foregroundStyle(Theme.moon)
                                        Text(lesson.summary).font(.subheadline).foregroundStyle(Theme.mist)
                                    }
                                    Spacer()
                                    Text(model.lesson?.id == lesson.id ? "In progress" : "\(lesson.steps.count) steps")
                                        .font(.caption)
                                        .foregroundStyle(Theme.mist)
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(Theme.dusk)
                            .accessibilityHint(model.completedLessons.contains(lesson.id) ? "Done. Starts it again." : "Starts the lesson")
                        }
                    } header: {
                        TrackLabel(track: track, detail: nil).textCase(nil)
                    }
                }
                Section {
                    Toggle("Show tips on each tab", isOn: Binding { !model.tipsHidden } set: { model.tipsHidden = !$0 })
                        .tint(Theme.amber)
                        .listRowBackground(Theme.dusk)
                } footer: {
                    Text("A short tip appears the first time you open each tab.")
                }
            }
            .diceyScreen("Learn", showsHelp: false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .presentationBackground(Theme.night)
    }
}

/// The strip the guide sits in, under the navigation bar.
private struct CoachBar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal)
            .padding(.vertical, 8)
            .readableWidth(620)
            .background(Theme.night.opacity(0.95))
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.haze).frame(height: 1) }
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

private struct TrackLabel: View {
    let track: Lesson.Track
    let detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: track.symbol)
                .font(.title2)
                .foregroundStyle(Theme.amber)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(track.rawValue).font(.headline).foregroundStyle(Theme.moon)
                Text(track.blurb).font(.subheadline).foregroundStyle(Theme.mist).multilineTextAlignment(.leading)
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.cyan) }
            }
            Spacer(minLength: 0)
        }
        .padding(detail == nil ? 0 : 16)
        .background(detail == nil ? .clear : Theme.dusk, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// The question mark on every tab that opens the Learn page.
struct LearnButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Learn Dicey", systemImage: "questionmark.circle") { model.showingLearn = true }
    }
}

// MARK: - One-time tips

/// A tip appears once per tab, and never while a lesson is already guiding.
extension AppModel {
    var showsTips: Bool { lesson == nil && finishedTrack == nil && hasSeenWelcome && !tipsHidden }
}

extension View {
    /// Shows `tip` as a popover, except during the welcome screen or a lesson.
    func diceyTip(_ tip: some Tip) -> some View { modifier(DiceyTipModifier(tip: tip)) }
}

private struct DiceyTipModifier<T: Tip>: ViewModifier {
    @Environment(AppModel.self) private var model
    let tip: T

    func body(content: Content) -> some View {
        if model.showsTips { content.popoverTip(tip).tipBackground(Theme.dusk) } else { content }
    }
}

struct ChartTip: Tip {
    var title: Text { Text("Read any result") }
    var message: Text? { Text("Drag across the chart to see the chance of exactly, at least or at most that result.") }
    var image: Image? { Image(systemName: "hand.draw") }
}

struct BattleTip: Tip {
    var title: Text { Text("Play out a whole fight") }
    var message: Text? { Text("Switch to Battle to give each side hit points and attacks, and see who wins how often.") }
    var image: Image? { Image(systemName: "shield.lefthalf.filled") }
}

struct BlocksTip: Tip {
    var title: Text { Text("Blocks or text") }
    var message: Text? { Text("Every mechanic can be edited as blocks or written as text. Both always match.") }
    var image: Image? { Image(systemName: "square.stack.3d.up") }
}

struct HistoryTip: Tip {
    var title: Text { Text("Roll it again") }
    var message: Text? { Text("Tap any roll to open it on the Roll tab. Swipe left to delete one.") }
    var image: Image? { Image(systemName: "clock.arrow.circlepath") }
}
