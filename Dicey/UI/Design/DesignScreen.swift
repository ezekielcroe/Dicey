//
//  DesignScreen.swift
//  Dicey
//
//  The Design tab: systems and their mechanics in a sidebar, and the open
//  mechanic's workbench beside it. On narrow screens it collapses into a stack.
//

import SwiftUI

struct DesignScreen: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: Rename?
    @State private var newName = ""
    @State private var deletingSystem: DesignSystem?
    @State private var columns = NavigationSplitViewVisibility.all

    private enum Rename { case system(DesignSystem.ID), mechanic(SavedMechanic.ID) }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $model.selection) {
                ForEach(model.systems) { system in
                    Section {
                        ForEach(system.mechanics) { mechanic in
                            NavigationLink(value: mechanic.id) { row(mechanic, in: system) }
                                .listRowBackground(model.selection == mechanic.id ? Theme.dusk : Theme.night)
                                .contextMenu { mechanicMenu(mechanic) }
                        }
                        .onDelete { model.systems[index(system)].mechanics.remove(atOffsets: $0) }
                        .onMove { model.systems[index(system)].mechanics.move(fromOffsets: $0, toOffset: $1) }
                    } header: {
                        header(system)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.night)
            .navigationTitle("Design")
            .toolbarBackground(Theme.night, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { newMenu }
                ToolbarItem(placement: .topBarTrailing) { LearnButton() }
            }
        } detail: {
            if let id = model.selection, model.mechanicIndex(id) != nil {
                NavigationStack { Workbench(id: id).id(id) }
            } else {
                ContentUnavailableView {
                    Label("Pick a mechanic", systemImage: "pencil.and.ruler")
                } description: {
                    Text("Open one from the list, start from a template, or branch an example.")
                } actions: {
                    Button("Show mechanics") { columns = .all }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.cyan)
                        .foregroundStyle(Theme.night)
                }
                .foregroundStyle(Theme.mist)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .coachInset()
                    .background(Theme.night)
            }
        }
        // The workbench keeps the full width; the list slides over it when shown,
        // and gets out of the way once a mechanic is open.
        .navigationSplitViewStyle(.prominentDetail)
        .onAppear { columns = model.selection == nil ? .all : .detailOnly }
        .onChange(of: model.selection) { columns = model.selection == nil ? .all : .detailOnly }
        .tint(Theme.cyan)
        .alert("Rename", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }) {
            TextField("Name", text: $newName)
            Button("Rename") { applyRename() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deletingSystem?.name ?? "")” and its \(deletingSystem?.mechanics.count ?? 0) mechanics?",
                            isPresented: Binding { deletingSystem != nil } set: { if !$0 { deletingSystem = nil } },
                            titleVisibility: .visible) {
            Button("Delete system", role: .destructive) {
                model.systems.removeAll { $0.id == deletingSystem?.id }
            }
        } message: {
            Text("This can’t be undone.")
        }
    }

    // MARK: Rows

    private func row(_ mechanic: SavedMechanic, in system: DesignSystem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(mechanic.name).foregroundStyle(Theme.moon)
            if let parent = mechanic.variantOf.flatMap({ p in system.mechanics.first { $0.id == p } }) {
                Label("Variant of \(parent.name)", systemImage: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(Theme.mist)
            }
        }
        .padding(.leading, mechanic.variantOf == nil ? 0 : 12)
    }

    private func header(_ system: DesignSystem) -> some View {
        HStack {
            Text(system.name)
            Spacer()
            Menu("Options for \(system.name)", systemImage: "ellipsis.circle") {
                Button("New mechanic here", systemImage: "plus") { model.newMechanic(in: system.id) }
                Button("Rename", systemImage: "pencil") {
                    newName = system.name
                    renaming = .system(system.id)
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deletingSystem = system }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Theme.cyan)
        }
    }

    @ViewBuilder
    private func mechanicMenu(_ mechanic: SavedMechanic) -> some View {
        Button("Rename", systemImage: "pencil") {
            newName = mechanic.name
            renaming = .mechanic(mechanic.id)
        }
        Button("Branch a variant", systemImage: "arrow.triangle.branch") { model.branch(mechanic.id) }
        Menu("Move to", systemImage: "folder") {
            ForEach(model.systems) { system in
                Button(system.name) { model.move(mechanic.id, to: system.id) }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { model.delete(mechanic.id) }
    }

    private var newMenu: some View {
        Menu("New", systemImage: "plus") {
            Button("Blank mechanic", systemImage: "doc") { model.newMechanic() }
            Menu("From a template", systemImage: "square.on.square") {
                ForEach(Template.all) { template in
                    Button(template.name) { model.newMechanic(from: template) }
                }
            }
            Divider()
            Button("New system", systemImage: "folder.badge.plus") {
                model.systems.append(DesignSystem(name: "New system"))
                newName = "New system"
                renaming = .system(model.systems.last!.id)
            }
        }
    }

    // MARK: Helpers

    private func index(_ system: DesignSystem) -> Int {
        model.systems.firstIndex { $0.id == system.id }!
    }

    private func applyRename() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        switch renaming {
        case .system(let id):
            if let i = model.systems.firstIndex(where: { $0.id == id }) { model.systems[i].name = name }
        case .mechanic(let id):
            if let i = model.mechanicIndex(id) { model.systems[i.system].mechanics[i.mechanic].name = name }
        case nil:
            break
        }
    }
}
