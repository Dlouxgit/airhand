import SwiftUI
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
        XCTAssertEqual(InputPage.input.swiping(right), .computer)
        XCTAssertEqual(InputPage.shortcuts.swiping(right), .shortcuts)
        XCTAssertEqual(InputPage.computer.swiping(right), .shortcuts)
        XCTAssertEqual(InputPage.computer.swiping(left), .input)
        XCTAssertEqual(InputPage.shortcuts.swiping(left), .computer)
        XCTAssertEqual(InputPage.input.swiping(left), .input)
        XCTAssertEqual(InputPage.shortcuts.swiping(CGSize(width: 50, height: 80)), .shortcuts)
        XCTAssertEqual(InputPage.input.swiping(CGSize(width: 12, height: 0)), .input)
    }

    @MainActor
    func testDesktopTypingAccessoryIsOnlyOneRow() {
        for os in [OsKind.mac, .windows, .linux] {
            let page = InputPageState()
            page.os = os
            let keyboard = KeyboardState()
            let bar = KeyBar(state: keyboard, page: page, switchPage: { _ in }, hide: {})
            let host = UIHostingController(rootView: bar)
            host.safeAreaRegions = []
            let size = host.sizeThatFits(in: CGSize(width: 393, height: 200))
            XCTAssertEqual(size.height, 42, accuracy: 1)
            XCTAssertEqual(KeyBar.height(for: os), size.height, accuracy: 1)
            keyboard.composing = "ru tu"
            XCTAssertEqual(host.sizeThatFits(in: CGSize(width: 393, height: 200)).height, 42, accuracy: 1)
        }
    }

    @MainActor
    func testPinyinPreviewStaysAboveKeyboardAndClearsOnCommit() {
        let preview = CompositionPreview()
        let field = KeyField()
        let area = CGRect(x: 12, y: 55, width: 369, height: 378)
        var sent = [String]()
        field.onComposing = { preview.update($0, in: area) }
        field.onText = { sent.append($0) }
        field.setMarkedText("ru tu", selectedRange: NSRange(location: 5, length: 0))
        field.sendActions(for: .editingChanged)
        XCTAssertEqual(preview.text, "ru tu")
        XCTAssertTrue(sent.isEmpty)
        XCTAssertFalse(preview.isHidden)
        XCTAssertFalse(preview.isUserInteractionEnabled)
        XCTAssertTrue(area.contains(preview.frame))
        preview.update(String(repeating: "ru tu ", count: 30), in: area)
        XCTAssertTrue(area.contains(preview.frame))
        field.text = "如图"
        field.unmarkText()
        field.sendActions(for: .editingChanged)
        XCTAssertTrue(preview.isHidden)
        XCTAssertEqual(sent, ["如图"])
    }

    func testComputerPagesAreIndependentOfShortcuts() {
        XCTAssertEqual(InputPage.allCases, [.input, .computer, .shortcuts])
        let page = InputPageState()
        page.selected = .computer
        page.functionKeys = true
        XCTAssertEqual(page.selected, .computer)
        page.selected = .shortcuts
        page.selected = .computer
        XCTAssertFalse(page.functionKeys)
    }

    @MainActor
    func testComputerKeyboardSwipeAndTap() {
        let page = InputPageState()
        page.selected = .computer
        func swipe(_ x: CGFloat, _ y: CGFloat = 0, from start: CGFloat = 150) -> KeyboardPageSwipe {
            let gesture = KeyboardPageSwipe(page: page)
            gesture.begin(at: CGPoint(x: 150, y: start), height: 368)
            if gesture.state == .possible {
                gesture.finish(at: CGPoint(x: 150 + x, y: start + y))
            }
            return gesture
        }
        let forward = swipe(-90, 8)
        XCTAssertTrue(forward.delaysTouchesBegan)
        XCTAssertTrue(forward.cancelsTouchesInView)
        XCTAssertEqual(forward.state, .recognized)
        XCTAssertTrue(page.functionKeys)
        XCTAssertEqual(swipe(4, 2).state, .failed)
        XCTAssertEqual(swipe(22).state, .recognized)
        _ = swipe(60, 100)
        _ = swipe(-90)
        XCTAssertTrue(page.functionKeys)
        XCTAssertEqual(swipe(80).state, .recognized)
        XCTAssertFalse(page.functionKeys)
        XCTAssertEqual(swipe(-80, from: 16).state, .failed)
        XCTAssertEqual(swipe(-80, from: 360).state, .failed)
        page.selected = .shortcuts
        XCTAssertEqual(swipe(-80).state, .failed)
        XCTAssertFalse(page.functionKeys)
    }

    @MainActor
    func testKeyboardHoldAndSecondFingerReleaseKeysToControls() async throws {
        let page = InputPageState()
        page.selected = .computer
        let start = CGPoint(x: 150, y: 80)
        let held = KeyboardPageSwipe(page: page)
        held.begin(at: start, height: 220)
        let chord = KeyboardPageSwipe(page: page)
        chord.begin(at: start, height: 220)
        chord.begin(at: CGPoint(x: 80, y: 130), height: 220)
        XCTAssertEqual(chord.state, .failed)
        let slowSwipe = KeyboardPageSwipe(page: page)
        slowSwipe.begin(at: start, height: 220)
        slowSwipe.track(CGPoint(x: 128, y: 80))
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(held.state, .failed)
        XCTAssertEqual(slowSwipe.state, .possible)
        slowSwipe.finish(at: CGPoint(x: 60, y: 82))
        XCTAssertTrue(page.functionKeys)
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

extension RemoteKeyboardTests {
    private func capture(_ state: KeyboardState) -> () -> [String] {
        var sequence: [String] = []
        state.send = { events in
            for event in events {
                if let code = event.str("code"), let down = event["down"] as? Bool {
                    sequence.append(code + (down ? "↓" : "↑"))
                }
            }
        }
        return { sequence }
    }

    @MainActor
    func testTwoIndependentKeyContacts() {
        let state = KeyboardState(), shift = KeyContact(), letter = KeyContact()
        let sequence = capture(state)
        shift.computer = true
        letter.computer = true
        shift.keyboard = state
        letter.keyboard = state
        shift.code = "ShiftLeft"
        letter.code = "KeyA"
        XCTAssertTrue(shift.begin())
        XCTAssertEqual(sequence(), ["ShiftLeft↓"])
        XCTAssertTrue(letter.begin())
        letter.finish(tap: true)
        XCTAssertTrue(state.shifted)
        letter.code = "KeyB"
        XCTAssertTrue(letter.begin())
        shift.finish(tap: true)
        XCTAssertFalse(state.shifted)
        letter.finish(tap: true)
        XCTAssertEqual(sequence(), ["ShiftLeft↓", "KeyA↓", "KeyA↑", "KeyB↓", "ShiftLeft↑", "KeyB↑"])
    }

    func testComputerKeyboardDoesNotLatchByDefault() {
        let state = KeyboardState()
        let sequence = capture(state)
        XCTAssertFalse(state.combinationMode)
        state.endKey(state.beginKey("ShiftLeft", computer: true), tap: true)
        XCTAssertFalse(state.shifted)
        state.endKey(state.beginKey("KeyA", computer: true), tap: true)
        XCTAssertEqual(sequence(), ["ShiftLeft↓", "ShiftLeft↑", "KeyA↓", "KeyA↑"])
    }

    func testComputerComboSendsSelectedModifiersOnce() {
        let state = KeyboardState()
        let sequence = capture(state)
        state.setCombinationMode(true)
        func tap(_ code: String) {
            state.endKey(state.beginKey(code, computer: true), tap: true)
        }
        tap("MetaLeft")
        tap("ShiftLeft")
        XCTAssertTrue(sequence().isEmpty)
        XCTAssertTrue(state.shifted)
        tap("KeyD")
        tap("KeyA")
        XCTAssertEqual(sequence(), ["MetaLeft↓", "ShiftLeft↓", "KeyD↓", "KeyD↑", "ShiftLeft↑", "MetaLeft↑",
                                    "KeyA↓", "KeyA↑"])
        tap("ShiftLeft")
        tap("ShiftLeft")
        XCTAssertFalse(state.shifted)
        tap("MetaLeft")
        state.setCombinationMode(false)
        XCTAssertTrue(state.mods.isEmpty)
        XCTAssertEqual(sequence().count, 8)
    }

    func testHeldModifierForSystemKeyboardAndOtherKeys() {
        let state = KeyboardState()
        let sequence = capture(state)
        let shift = state.beginKey("ShiftLeft")
        state.text("a")
        state.press("ArrowRight")
        state.endKey(shift, tap: true)
        XCTAssertEqual(sequence(), ["ShiftLeft↓", "KeyA↓", "KeyA↑", "ArrowRight↓", "ArrowRight↑", "ShiftLeft↑"])
        XCTAssertFalse(state.shifted)
    }

    func testCancelAndReleaseInReverseOrder() {
        let state = KeyboardState()
        let sequence = capture(state)
        let meta = state.beginKey("MetaLeft")
        let shift = state.beginKey("ShiftLeft")
        let letter = state.beginKey("KeyD")
        state.releaseAll()
        state.repeatKey(letter)
        for id in [meta, shift, letter] { state.endKey(id, tap: true) }
        XCTAssertEqual(sequence(), ["MetaLeft↓", "ShiftLeft↓", "KeyD↓", "KeyD↑", "ShiftLeft↑", "MetaLeft↑"])
        XCTAssertTrue(state.mods.isEmpty)
    }

    func testTapThenLetterAndSharedShift() {
        let state = KeyboardState()
        let sequence = capture(state)
        state.endKey(state.beginKey("ShiftLeft"), tap: true)
        XCTAssertEqual(state.state("ShiftLeft"), .once)
        let letter = state.beginKey("KeyC")
        let symbol = state.beginKey("Digit1", shift: true)
        state.endKey(letter, tap: true)
        XCTAssertTrue(state.shifted)
        state.endKey(symbol, tap: true)
        XCTAssertFalse(state.shifted)
        XCTAssertEqual(sequence().suffix(6), ["ShiftLeft↓", "KeyC↓", "Digit1↓", "KeyC↑", "Digit1↑", "ShiftLeft↑"])
    }
}
