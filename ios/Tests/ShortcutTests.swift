import XCTest
@testable import Airhand

final class ShortcutTests: XCTestCase {
    func testCopyUsesRemoteOperatingSystem() {
        XCTAssertEqual(ShortcutProfiles.defaults(for: .mac).first { $0.id == "combo_copy_mac" }?.codes, ["MetaLeft", "KeyC"])
        XCTAssertEqual(ShortcutProfiles.defaults(for: .windows).first { $0.id == "combo_copy" }?.codes, ["ControlLeft", "KeyC"])
        XCTAssertEqual(ShortcutProfiles.defaults(for: .linux).first { $0.id == "combo_copy" }?.codes, ["ControlLeft", "KeyC"])
    }

    func testOnlyKeyboardKeys() {
        XCTAssertTrue(SavedShortcut.isKey("MetaLeft"))
        XCTAssertTrue(SavedShortcut.isKey("PrintScreen"))
        XCTAssertFalse(SavedShortcut.isKey("mouse:left"))
        XCTAssertFalse(SavedShortcut.isKey("wheel:up"))
        XCTAssertFalse(SavedShortcut.isKey("pad:a"))
        XCTAssertFalse(SavedShortcut(id: "custom:x", title: "X", codes: ["ControlLeft", "AltLeft", "ShiftLeft", "MetaLeft", "KeyA"]).isValid)
    }

    func testModifiersArePressedFirst() {
        XCTAssertEqual(SavedShortcut.ordered(["KeyC", "ControlLeft", "ShiftLeft"]), ["ControlLeft", "ShiftLeft", "KeyC"])
        XCTAssertEqual(SavedShortcut.ordered(["MetaLeft", "Tab"]), ["MetaLeft", "Tab"])
    }

    func testSavedListKeepsOrderAndPicksUpNewPresets() {
        let defaults = ShortcutProfiles.merge(nil, for: .linux)
        XCTAssertEqual(defaults.map(\.id), ShortcutProfiles.defaults(for: .linux).map(\.id))

        // 用户把复制挪到最前、加了一个自己的；保存的列表里少了一个内置的（新版本加的）、多了一个已经去掉的内置的
        let custom = SavedShortcut(id: "custom:1", title: "Find", codes: ["ControlLeft", "KeyF"])
        let saved = [defaults.first { $0.id == "combo_copy" }!, custom, SavedShortcut(id: "combo_gone", title: nil, codes: ["KeyG"])]
            + defaults.filter { $0.id != "combo_copy" && $0.id != "combo_undo" }
        let merged = ShortcutProfiles.merge(saved, for: .linux)
        XCTAssertEqual(merged.first?.id, "combo_copy")
        XCTAssertEqual(merged[1], custom)
        XCTAssertEqual(merged.last?.id, "combo_undo")
        XCTAssertEqual(merged.count, defaults.count + 1)
    }
}

final class RemoteKeyboardTests: XCTestCase {
    func testSwipePagesAndIgnoreVerticalScroll() {
        let right = CGSize(width: 60, height: 8)
        let left = CGSize(width: -60, height: 8)
        XCTAssertEqual(InputPage.input.swiping(right), .shortcuts)
        XCTAssertEqual(InputPage.shortcuts.swiping(right), .computer)
        XCTAssertEqual(InputPage.computer.swiping(right), .computer)
        XCTAssertEqual(InputPage.computer.swiping(left), .shortcuts)
        XCTAssertEqual(InputPage.shortcuts.swiping(left), .input)
        XCTAssertEqual(InputPage.input.swiping(left), .input)
        XCTAssertEqual(InputPage.shortcuts.swiping(CGSize(width: 50, height: 80)), .shortcuts)
        XCTAssertEqual(InputPage.input.swiping(CGSize(width: 12, height: 0)), .input)
    }

    func testOneShotModifierAndIMEText() {
        let keyboard = KeyboardState()
        var events: [JSON] = []
        keyboard.send = { events += $0 }
        keyboard.tap("MetaLeft")
        XCTAssertTrue(events.isEmpty)
        keyboard.tap("KeyC")
        XCTAssertEqual(events.map { $0.str("code") }, ["MetaLeft", "KeyC", "KeyC", "MetaLeft"])
        XCTAssertEqual(events.map { $0["down"] as? Bool }, [true, true, false, false])
        keyboard.text("中文")
        XCTAssertEqual(events.last?.str("text"), "中文")
        XCTAssertEqual(keyboard.state("MetaLeft"), .off)
    }

    func testLockedModifierAcrossFunctionKeys() {
        let keyboard = KeyboardState()
        var codes: [String] = []
        keyboard.send = { codes += $0.compactMap { $0.str("code") } }
        keyboard.tap("ControlLeft")
        keyboard.tap("ControlLeft")
        keyboard.tap("F5")
        keyboard.tap("ArrowLeft")
        keyboard.tap("ControlLeft")
        keyboard.tap("Enter")
        XCTAssertEqual(codes, ["ControlLeft", "F5", "F5", "ControlLeft",
                               "ControlLeft", "ArrowLeft", "ArrowLeft", "ControlLeft", "Enter", "Enter"])
    }
}
