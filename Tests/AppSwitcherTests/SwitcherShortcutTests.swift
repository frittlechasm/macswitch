import AppKit
import Carbon
import CoreGraphics
#if canImport(Testing)
import Testing
#elseif canImport(XCTest)
import XCTest
#else
#error("AppSwitcherTests requires Swift Testing or XCTest")
#endif
@testable import AppSwitcher

private let tab = CGKeyCode(kVK_Tab)

#if canImport(Testing)
@Test func commandTabIsAnOptInExperimentalShortcut() {
    #expect(SwitcherShortcut.commandTab.settingsDisplayName == "Command-Tab (Experimental)")
    #expect(SwitcherShortcut.commandTab.eventModifierFlags == [.command])
    #expect(!SwitcherShortcut.automaticFallbacks.contains(.commandTab))
    #expect(SwitcherShortcut.automaticFallbacks.contains(.defaultShortcut))
}

@Test func interceptsOnlyCommandTabAndCommandShiftTab() {
    #expect(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand]))
    #expect(CommandTabEventFilter.shouldIntercept(type: .keyUp, keyCode: tab, flags: [.maskCommand, .maskShift]))
    #expect(!CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: []))
    #expect(!CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand, .maskAlternate]))
    #expect(!CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand, .maskControl]))
    #expect(!CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: CGKeyCode(kVK_ANSI_A), flags: [.maskCommand]))
}
#elseif canImport(XCTest)
final class SwitcherShortcutTests: XCTestCase {
    func testCommandTabIsAnOptInExperimentalShortcut() {
        XCTAssertEqual(SwitcherShortcut.commandTab.settingsDisplayName, "Command-Tab (Experimental)")
        XCTAssertEqual(SwitcherShortcut.commandTab.eventModifierFlags, [.command])
        XCTAssertFalse(SwitcherShortcut.automaticFallbacks.contains(.commandTab))
        XCTAssertTrue(SwitcherShortcut.automaticFallbacks.contains(.defaultShortcut))
    }

    func testInterceptsOnlyCommandTabAndCommandShiftTab() {
        XCTAssertTrue(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand]))
        XCTAssertTrue(CommandTabEventFilter.shouldIntercept(type: .keyUp, keyCode: tab, flags: [.maskCommand, .maskShift]))
        XCTAssertFalse(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: []))
        XCTAssertFalse(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand, .maskAlternate]))
        XCTAssertFalse(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: tab, flags: [.maskCommand, .maskControl]))
        XCTAssertFalse(CommandTabEventFilter.shouldIntercept(type: .keyDown, keyCode: CGKeyCode(kVK_ANSI_A), flags: [.maskCommand]))
    }
}
#endif
