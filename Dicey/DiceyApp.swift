//
//  DiceyApp.swift
//  Dicey
//

import SwiftUI
import TipKit

@main
struct DiceyApp: App {
    @State private var model = AppModel()

    init() {
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .fontDesign(.rounded)
                .tint(Theme.cyan)
                // The brand is a night table: the gradient curve only reads on dark.
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            tab(RollScreen(), "Roll", "dice", .roll)
            tab(VersusScreen(), "Versus", "person.2", .versus)
            tab(DesignScreen(), "Design", "pencil.and.ruler", .design)
            tab(HistoryScreen(), "History", "clock.arrow.circlepath", .history)
        }
        .sheet(isPresented: Binding { !model.hasSeenWelcome && model.lesson == nil } set: { if !$0 { model.hasSeenWelcome = true } }) {
            WelcomeSheet()
        }
        .sheet(isPresented: $model.showingLearn) { LearnSheet() }
    }

    private func tab(_ screen: some View, _ title: String, _ symbol: String, _ tag: AppTab) -> some View {
        screen
            .tabItem { Label(title, systemImage: symbol) }
            .tag(tag)
            .toolbarBackground(Theme.night, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}
