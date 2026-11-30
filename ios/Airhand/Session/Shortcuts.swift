import SwiftUI
import Observation

/// A shortcut is local to the controller. The wire protocol still receives ordinary key edges.
struct SavedShortcut: Codable, Identifiable, Equatable {
    var id: String
    var title: String?
    var codes: [String]

    func label() -> String { title ?? L.t(id) }
}

enum ShortcutProfiles {
    private static let file = "shortcuts.json"

    static func defaults(for os: OsKind) -> [SavedShortcut] {
        let items: [(String, [String])]
        switch os {
        case .mac:
            items = [("combo_cmd_tab", ["MetaLeft", "Tab"]), ("combo_spotlight", ["MetaLeft", "Space"]),
                     ("combo_mission_control", ["ControlLeft", "ArrowUp"]), ("combo_cmd_w", ["MetaLeft", "KeyW"]),
                     ("combo_cmd_q", ["MetaLeft", "KeyQ"]), ("combo_force_quit", ["MetaLeft", "AltLeft", "Escape"]),
                     ("combo_lock_mac", ["ControlLeft", "MetaLeft", "KeyQ"]), ("combo_screenshot_mac", ["MetaLeft", "ShiftLeft", "Digit5"]),
                     ("combo_copy_mac", ["MetaLeft", "KeyC"]), ("combo_paste_mac", ["MetaLeft", "KeyV"]),
                     ("combo_undo_mac", ["MetaLeft", "KeyZ"])]
        case .windows:
            items = [("combo_ctrl_alt_del", ["ControlLeft", "AltLeft", "Delete"]), ("combo_alt_tab", ["AltLeft", "Tab"]),
                     ("combo_win", ["MetaLeft"]), ("combo_win_d", ["MetaLeft", "KeyD"]),
                     ("combo_win_e", ["MetaLeft", "KeyE"]), ("combo_win_l", ["MetaLeft", "KeyL"]),
                     ("combo_alt_f4", ["AltLeft", "F4"]), ("combo_task_manager", ["ControlLeft", "ShiftLeft", "Escape"]),
                     ("combo_copy", ["ControlLeft", "KeyC"]), ("combo_paste", ["ControlLeft", "KeyV"]),
                     ("combo_undo", ["ControlLeft", "KeyZ"]), ("combo_print_screen", ["PrintScreen"])]
        case .linux:
            items = [("combo_alt_tab", ["AltLeft", "Tab"]), ("combo_copy", ["ControlLeft", "KeyC"]),
                     ("combo_paste", ["ControlLeft", "KeyV"]), ("combo_undo", ["ControlLeft", "KeyZ"])]
        case .android, .ios, .unknown:
            items = []
        }
        return items.map { SavedShortcut(id: $0.0, title: nil, codes: $0.1) }
    }

    static func load(for os: OsKind) -> [SavedShortcut] {
        let profiles = SharedStore.read(file, as: [String: [SavedShortcut]].self) ?? [:]
        return profiles[os.rawValue] ?? defaults(for: os)
    }

    static func save(_ shortcuts: [SavedShortcut], for os: OsKind) {
        var profiles = SharedStore.read(file, as: [String: [SavedShortcut]].self) ?? [:]
        profiles[os.rawValue] = shortcuts
        SharedStore.write(file, profiles)
    }
}

@Observable final class ShortcutPanelModel {
    let os: OsKind
    var items: [SavedShortcut]
    var editing = false

    init(os: OsKind) {
        self.os = os
        items = ShortcutProfiles.load(for: os)
    }

    func reload() { items = ShortcutProfiles.load(for: os) }

    func upsert(_ item: SavedShortcut) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        persist()
    }

    func move(_ index: Int, by offset: Int) {
        let destination = index + offset
        guard items.indices.contains(index), items.indices.contains(destination) else { return }
        items.swapAt(index, destination)
        persist()
    }

    func delete(_ item: SavedShortcut) {
        guard item.id.hasPrefix("custom:") else { return }
        items.removeAll { $0.id == item.id }
        persist()
    }

    private func persist() { ShortcutProfiles.save(items, for: os) }
}

struct ShortcutEditor: View {
    let original: SavedShortcut
    let os: OsKind
    let save: (SavedShortcut) -> Void
    let close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var codes: [String]
    @State private var picking = false

    init(shortcut: SavedShortcut, os: OsKind, save: @escaping (SavedShortcut) -> Void,
         close: (() -> Void)? = nil) {
        original = shortcut
        self.os = os
        self.save = save
        self.close = close
        _title = State(initialValue: shortcut.title ?? (shortcut.id.hasPrefix("custom:") ? "" : L.t(shortcut.id)))
        _codes = State(initialValue: shortcut.codes)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(L.t("shortcut_name"), text: $title)
                Button {
                    picking = true
                } label: {
                    HStack {
                        Text(L.t("shortcut_keys"))
                        Spacer()
                        Text(codes.isEmpty ? L.t("shortcut_pick") : codes.map { GameItem.keyLabel($0, os: os) }.joined(separator: " + "))
                            .foregroundStyle(Theme.sub)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(L.t("shortcut_edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel")) { finish() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("ok")) {
                        var item = original
                        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        item.title = name == L.t(original.id) && !original.id.hasPrefix("custom:") ? nil : name
                        item.codes = codes
                        save(item)
                        finish()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || codes.isEmpty)
                }
            }
        }
        .sheet(isPresented: $picking) {
            KeyPicker(initial: codes, os: os, keyboardOnly: true, maxKeys: 4) { codes = $0 }
        }
        .preferredColorScheme(.dark)
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }
}
