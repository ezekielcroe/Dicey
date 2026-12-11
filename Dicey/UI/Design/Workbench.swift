//
//  Workbench.swift
//  Dicey
//
//  Where a mechanic is built and analysed. On wide screens the builder and
//  the analysis sit side by side; on narrow ones a switch flips between them.
//
//  The saved text is the source of truth. Blocks edit a parsed copy (`draft`)
//  and write it back as text; text edits are parsed into the draft whenever
//  they're valid, so both views always show the same mechanic.
//

import SwiftUI
import TipKit

struct Workbench: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let id: SavedMechanic.ID

    @AppStorage("design.buildMode") private var buildMode = BuildMode.blocks
    @State private var showsAnalysis = false
    @State private var draft: Mechanic?
    @State private var parseError: Notation.ParseError?
    @State private var overrides: [String: Int] = [:]

    var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    buildPane.frame(minWidth: 340, maxWidth: .infinity)
                    Rectangle().fill(Theme.haze).frame(width: 1).ignoresSafeArea(edges: .bottom)
                    CoachScrollView { analysis.padding(20) }.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    Picker("Show", selection: $showsAnalysis) {
                        Text("Build").tag(false)
                        Text("Analyse").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
                    if showsAnalysis { CoachScrollView { analysis.padding() } } else { buildPane }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .coachInset()
        .background(Theme.night)
        .navigationTitle(saved.name)
        .toolbarRole(.editor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.night, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Branch a variant", systemImage: "arrow.triangle.branch") { model.branch(id) }
            }
        }
        .onAppear(perform: reparse)
        .onChange(of: saved.text, reparse)
        // Lessons point at controls; make sure the pane holding them is showing.
        .onChange(of: model.currentMark, initial: true) {
            guard let mark = model.currentMark else { return }
            if mark.isInAnalysis {
                showsAnalysis = true
            } else if mark == .poolsLayer || mark == .outcomesLayer {
                showsAnalysis = false
                buildMode = .blocks
            } else if mark == .buildPicker {
                showsAnalysis = false
            }
        }
    }

    // MARK: Build

    private var buildPane: some View {
        VStack(spacing: 0) {
            Picker("Edit as", selection: $buildMode) {
                Text("Blocks").tag(BuildMode.blocks)
                Text("Text").tag(BuildMode.text)
            }
            .pickerStyle(.segmented)
            .coachMark(.buildPicker)
            .diceyTip(BlocksTip())
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if buildMode == .text {
                MechanicTextEditor(text: savedBinding.text, error: parseError)
            } else if draft != nil {
                CoachScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let parseError { textProblem(parseError, stale: true) }
                        MechanicBlocks(mechanic: blocksBinding) { buildMode = .text }
                    }
                    .padding(16)
                }
            } else if let parseError {
                textProblem(parseError, stale: false).padding(16)
                Spacer()
            }
        }
    }

    private func textProblem(_ error: Notation.ParseError, stale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(error.line.map { "Line \($0): \(error.message)" } ?? error.message,
                  systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.rose)
            Text(stale ? "The blocks show the last version that worked. Editing them replaces the text."
                       : "Fix the text to edit this mechanic as blocks.")
                .font(.footnote)
                .foregroundStyle(Theme.mist)
            Button("Edit as text") { buildMode = .text }
                .font(.footnote.bold())
                .foregroundStyle(Theme.cyan)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.rose.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Analyse

    @ViewBuilder
    private var analysis: some View {
        if let draft {
            VStack(alignment: .leading, spacing: 32) {
                MechanicAnalysis(name: saved.name, mechanic: draft, overrides: $overrides)
                if draft.issues.isEmpty {
                    DesignTools(id: id, mechanic: draft, overrides: overrides) { name, value in
                        guard var m = self.draft, let i = m.params.firstIndex(where: { $0.name == name }) else { return }
                        m.params[i].value = value
                        m.params[i].range = min(m.params[i].range.lowerBound, value)...max(m.params[i].range.upperBound, value)
                        blocksBinding.wrappedValue = m
                        overrides[name] = nil
                    }
                }
            }
        } else {
            Text("Fix the text to see the odds.")
                .foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    // MARK: State

    private var saved: SavedMechanic { savedBinding.wrappedValue }

    /// The saved mechanic, looked up by id so a deletion elsewhere can't leave a stale index.
    private var savedBinding: Binding<SavedMechanic> {
        Binding {
            model.mechanicIndex(id).map { model.systems[$0.system].mechanics[$0.mechanic] }
                ?? SavedMechanic(name: "", text: "")
        } set: { new in
            if let i = model.mechanicIndex(id) { model.systems[i.system].mechanics[i.mechanic] = new }
        }
    }

    private var blocksBinding: Binding<Mechanic> {
        Binding { draft ?? Mechanic() } set: { new in
            draft = new
            savedBinding.wrappedValue.text = Notation.format(new)
        }
    }

    private func reparse() {
        do {
            let parsed = try Notation.parseMechanic(saved.text)
            if parsed != draft { draft = parsed }
            parseError = nil
        } catch {
            parseError = error
        }
    }
}

// MARK: - Text editor

struct MechanicTextEditor: View {
    @Binding var text: String
    let error: Notation.ParseError?
    @State private var showsSyntax = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error {
                Label(error.line.map { "Line \($0): \(error.message)" } ?? error.message,
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.rose)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.rose.opacity(0.12))
            }
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .fontDesign(.monospaced)
                .foregroundStyle(Theme.moon)
                .scrollContentBackground(.hidden)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .padding(.horizontal, 12)
                .accessibilityLabel("Mechanic text")

            DisclosureGroup("Syntax", isExpanded: $showsSyntax) {
                Text(Self.syntax)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Theme.mist)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
            .tint(Theme.cyan)
            .padding(16)
            .background(Theme.dusk)
        }
    }

    static let syntax = """
        param skill = 3 in 1...10      a number to vary
        pool = (skill)d6kh2            dice: kh kl dl dh r rr x !! cs
        fx = 3d{0,0,1,1,2,3}           custom faces
        total = pool + skill * 2       + − × ( ) min max abs
          sum(p) highest(p, 2) lowest(p)
          count(p >= 5) width(p) height(p)
        Hit: total >= 10 and pool > 3  outcomes, first match wins
        Miss: otherwise
        # comments are ignored
        """
}
