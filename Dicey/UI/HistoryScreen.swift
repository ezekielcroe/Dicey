//
//  HistoryScreen.swift
//  Dicey
//
//  Every roll made on the Roll tab, newest first. Tap one to roll it again.
//

import SwiftUI

struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingClear = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if model.history.isEmpty {
                    EmptyState(title: "No rolls yet", symbol: "clock",
                               message: "Rolls you make on the Roll tab are listed here.")
                } else {
                    List {
                        ForEach(model.history) { entry in
                            Button { model.open(entry.config) } label: { HistoryRow(entry: entry) }
                                .listRowBackground(Theme.dusk)
                                .accessibilityHint("Opens this roll on the Roll tab")
                        }
                        .onDelete { model.history.remove(atOffsets: $0) }
                    }
                    .readableWidth(720)
                }
            }
            .diceyScreen("History")
            .toolbar {
                if !model.history.isEmpty {
                    Button("Clear", role: .destructive) { confirmingClear = true }
                }
            }
            .confirmationDialog("Clear all \(model.history.count) rolls?", isPresented: $confirmingClear,
                                titleVisibility: .visible) {
                Button("Clear history", role: .destructive) { model.history.removeAll() }
            } message: {
                Text("This can’t be undone.")
            }
        }
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Notation.format(entry.config))
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(Theme.moon)
                    Spacer()
                    Text(entry.date, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.mist)
                }
                RolledDiceRow(dice: entry.result.dice, counts: entry.config.countsSuccesses ? entry.config.success : nil, size: 30)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(entry.result.total)")
                    .font(.system(.title, weight: .heavy).monospacedDigit())
                    .foregroundStyle(Theme.amber)
                if let success = entry.isSuccess {
                    Text(success ? "Success" : "Miss")
                        .font(.caption.bold())
                        .foregroundStyle(success ? Theme.mint : Theme.rose)
                }
            }
            .frame(minWidth: 56, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }
}
