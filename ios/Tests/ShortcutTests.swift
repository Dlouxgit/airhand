import XCTest
@testable import Airhand

final class ShortcutTests: XCTestCase {
    func testCopyUsesRemoteOperatingSystem() {
        XCTAssertEqual(ShortcutProfiles.defaults(for: .mac).first { $0.id == "combo_copy_mac" }?.codes, ["MetaLeft", "KeyC"])
        XCTAssertEqual(ShortcutProfiles.defaults(for: .windows).first { $0.id == "combo_copy" }?.codes, ["ControlLeft", "KeyC"])
        XCTAssertEqual(ShortcutProfiles.defaults(for: .linux).first { $0.id == "combo_copy" }?.codes, ["ControlLeft", "KeyC"])
    }
}
