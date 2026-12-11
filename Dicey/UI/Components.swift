//
//  Components.swift
//  Dicey
//
//  Small controls shared by every screen.
//

import SwiftUI

/// A compact "− value +" control, sized for thumbs.
struct NumberStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var format: (Int) -> String = { "\($0)" }
    var tint = Theme.cyan

    var body: some View {
        HStack(spacing: 2) {
            button("minus", enabled: value > range.lowerBound) { value -= 1 }
            Text(format(value))
                .font(.system(.body, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.moon)
                .contentTransition(.numericText(value: Double(value)))
                .frame(minWidth: 44)
            button("plus", enabled: value < range.upperBound) { value += 1 }
        }
        .animation(.snappy(duration: 0.15), value: value)
        .accessibilityElement()
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(.footnote, weight: .bold))
                .frame(width: 36, height: 36)
                .background(Theme.dusk, in: Circle())
        }
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(enabled ? tint : Theme.haze)
        .disabled(!enabled)
    }
}

/// One labelled line in a list of settings, separated by a hairline.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder let control: Control

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { labels; Spacer(minLength: 8); control }
            VStack(alignment: .leading, spacing: 8) { labels; control }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.haze.opacity(0.6)).frame(height: 1) }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(Theme.moon)
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(Theme.mist)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A menu-style picker tinted to match its section.
struct OptionPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    var tint = Theme.cyan

    var body: some View {
        Menu {
            Picker("", selection: $selection) {
                ForEach(options, id: \.self) { Text(title($0)).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title(selection)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            // Never squeeze: a row that can't fit its controls stacks them instead.
            .fixedSize()
            .font(.system(.body, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Theme.dusk, in: Capsule())
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.section)
            .foregroundStyle(Theme.moon)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}

/// Lays children out left to right, wrapping onto new lines like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0,
                      height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1].items.append(i)
                rows[rows.count - 1].width += spacing + size.width
                rows[rows.count - 1].height = max(last.height, size.height)
            } else {
                rows.append(([i], size.width, size.height))
            }
        }
        return rows
    }
}

/// An empty screen that points back to the Roll tab, where everything starts.
struct EmptyState: View {
    @Environment(AppModel.self) private var model
    let title: String
    let symbol: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            Button("Go to Roll") { model.tab = .roll }
                .buttonStyle(.borderedProminent)
                .tint(Theme.cyan)
                .foregroundStyle(Theme.night)
        }
        .foregroundStyle(Theme.mist)
    }
}

/// Shared screen chrome: the night background behind scrolling content.
extension View {
    func diceyScreen(_ title: String, showsHelp: Bool = true) -> some View {
        self
            .coachInset(showsHelp)
            .scrollContentBackground(.hidden)
            .background(Theme.night)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.night, for: .navigationBar)
            .modifier(LearnToolbar(enabled: showsHelp))
    }

    /// The view as a sharp image, for sharing.
    @MainActor var renderedImage: Image? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 2
        return renderer.uiImage.map { Image(uiImage: $0) }
    }

    /// Keeps reading width comfortable on wide windows.
    func readableWidth(_ width: CGFloat = 640) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}

/// Adds the Learn button to a screen's toolbar. Kept as a separate modifier
/// so the toolbar's contents never change shape between updates.
private struct LearnToolbar: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.toolbar { ToolbarItem(placement: .topBarTrailing) { LearnButton() } }
        } else {
            content
        }
    }
}
