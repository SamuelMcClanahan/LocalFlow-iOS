import XCTest
@testable import HEX

/// A copy signed again by SideStore or iloader gets another App Group than Info.plist names.
final class SignedAppGroupTests: XCTestCase {
    private let configured = "group.local.localflow.ios"
    private let renamed = "group.local.localflow.ios.ABCDE12345"

    func testAnXcodeBuildKeepsItsOwnGroup() {
        XCTAssertEqual(pick([configured]), configured)
        XCTAssertEqual(pick([renamed, configured]), configured)
    }

    func testARenamedGroupIsFound() {
        XCTAssertEqual(pick([renamed]), renamed)
    }

    func testTheAppAndTheKeyboardAgreeWhateverTheOrder() {
        let other = "group.com.example.other.ABCDE12345"
        XCTAssertEqual(pick([other, renamed]), renamed)
        XCTAssertEqual(pick([renamed, other]), renamed)
        XCTAssertEqual(pick(["group.b", "group.a"]), "group.a")
        XCTAssertEqual(pick(["group.a", "group.b"]), "group.a")
    }

    func testAGroupTheSignatureLeavesOutIsPassedOver() {
        XCTAssertEqual(pick([configured, renamed], opens: { $0 == self.renamed }), renamed)
    }

    func testWithoutAUsableGroupTheConfiguredOneStays() {
        XCTAssertEqual(pick([]), configured)
        XCTAssertEqual(pick([renamed], opens: { _ in false }), configured)
    }

    func testGroupsAreReadFromInsideASignedProfile() throws {
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["Entitlements": ["com.apple.security.application-groups": [renamed]]],
            format: .xml, options: 0
        )
        let profile = Data([0x30, 0x82, 0x00, 0xFF]) + plist + Data([0xA0, 0x00, 0x3C, 0x3F])
        XCTAssertEqual(SignedAppGroup.groups(inProfile: profile), [renamed])
    }

    func testAnUnreadableProfileGrantsNothing() throws {
        XCTAssertEqual(SignedAppGroup.groups(inProfile: Data()), [])
        XCTAssertEqual(SignedAppGroup.groups(inProfile: Data("<?xml cut short".utf8)), [])
        let none = try PropertyListSerialization.data(fromPropertyList: ["Entitlements": [:]], format: .xml, options: 0)
        XCTAssertEqual(SignedAppGroup.groups(inProfile: none), [])
    }

    private func pick(_ granted: [String], opens: (String) -> Bool = { _ in true }) -> String {
        SignedAppGroup.pick(configured: configured, granted: granted, opens: opens)
    }
}
