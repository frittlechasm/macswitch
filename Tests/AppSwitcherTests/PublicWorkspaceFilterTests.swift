import ApplicationServices
import CoreGraphics
#if canImport(Testing)
import Testing
#elseif canImport(XCTest)
import XCTest
#else
#error("AppSwitcherTests requires Swift Testing or XCTest")
#endif
@testable import AppSwitcher

private let processIdentifier: pid_t = 42

#if canImport(Testing)
@Test func onlyOrdinaryWindowsDetermineCandidateOrder() {
    #expect(filteredIDsInVisibleWindowOrder() == ["front", "back"])
}

@Test func matchingConsumesStrongestSameProcessCandidatesInTieOrder() {
    #expect(filteredIDsForCompetingMatches() == ["first", "second"])
}

@Test func matchingRequiresMoreThanHalfOverlap() {
    #expect(filteredIDsAtThreshold() == [])
}

@Test func processPrefilterDoesNotChangeFilterResult() {
    #expect(filteredIDsWithAndWithoutProcessPrefilter() == [["ordinary"], ["ordinary"], ["ordinary"]])
}
#elseif canImport(XCTest)
final class PublicWorkspaceFilterTests: XCTestCase {
    func testOnlyOrdinaryWindowsDetermineCandidateOrder() {
        XCTAssertEqual(filteredIDsInVisibleWindowOrder(), ["front", "back"])
    }

    func testMatchingConsumesStrongestSameProcessCandidatesInTieOrder() {
        XCTAssertEqual(filteredIDsForCompetingMatches(), ["first", "second"])
    }

    func testMatchingRequiresMoreThanHalfOverlap() {
        XCTAssertEqual(filteredIDsAtThreshold(), [])
    }

    func testProcessPrefilterDoesNotChangeFilterResult() {
        XCTAssertEqual(filteredIDsWithAndWithoutProcessPrefilter(), [["ordinary"], ["ordinary"], ["ordinary"]])
    }
}
#endif

private func filteredIDsInVisibleWindowOrder() -> [String] {
    let front = makeCandidate(id: "front", frame: CGRect(x: 0, y: 0, width: 500, height: 500))
    let back = makeCandidate(id: "back", frame: CGRect(x: 600, y: 0, width: 500, height: 500))
    let floating = makeCandidate(id: "floating", frame: CGRect(x: 1200, y: 0, width: 320, height: 180))
    let visibleWindows = [
        makeVisibleWindow(frame: floating.frame, layer: 3),
        makeVisibleWindow(frame: back.frame, layer: 5),
        makeVisibleWindow(frame: front.frame, layer: 0),
        makeVisibleWindow(frame: back.frame, layer: 0)
    ]

    let result = PublicWorkspaceFilter().filter([back, front, floating], visibleWindows: visibleWindows)
    return result.map(\.id)
}

private func filteredIDsForCompetingMatches() -> [String] {
    let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let bestFrame = frame.offsetBy(dx: 5, dy: 0)
    let candidates = [
        makeCandidate(id: "perfect-other-process", frame: frame, processID: 7),
        makeCandidate(id: "weaker", frame: frame.offsetBy(dx: 20, dy: 0)),
        makeCandidate(id: "first", frame: bestFrame),
        makeCandidate(id: "second", frame: bestFrame)
    ]
    let window = makeVisibleWindow(frame: frame, layer: 0)

    let result = PublicWorkspaceFilter().filter(candidates, visibleWindows: [window, window])
    return result.map(\.id)
}

private func filteredIDsAtThreshold() -> [String] {
    let candidate = makeCandidate(
        id: "half-overlap",
        frame: CGRect(x: 0, y: 0, width: 100, height: 100)
    )
    let visibleWindow = makeVisibleWindow(
        frame: CGRect(x: 0, y: 0, width: 200, height: 100),
        layer: 0
    )

    let result = PublicWorkspaceFilter().filter([candidate], visibleWindows: [visibleWindow])
    return result.map(\.id)
}

/// Inventory skips apps outside `candidateProcessIdentifiers`. Only layer-zero owners may pass that prefilter,
/// and it must never change what `filter` returns. Returns: unfiltered result, prefiltered IDs, prefiltered result.
private func filteredIDsWithAndWithoutProcessPrefilter() -> [[String]] {
    let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let candidates = [
        makeCandidate(id: "elevated-only", frame: frame, processID: 7),
        makeCandidate(id: "ordinary", frame: frame),
        makeCandidate(id: "off-screen", frame: frame, processID: 9)
    ]
    let visibleWindows = [
        makeVisibleWindow(frame: frame, layer: 3, processID: 7),
        makeVisibleWindow(frame: frame, layer: 0)
    ]

    let filter = PublicWorkspaceFilter()
    let processIdentifiers = filter.candidateProcessIdentifiers(in: visibleWindows)
    let prefiltered = candidates.filter { processIdentifiers.contains($0.processIdentifier) }
    return [
        filter.filter(candidates, visibleWindows: visibleWindows).map(\.id),
        prefiltered.map(\.id),
        filter.filter(prefiltered, visibleWindows: visibleWindows).map(\.id)
    ]
}

private func makeCandidate(
    id: String,
    frame: CGRect,
    processID: pid_t = processIdentifier
) -> WindowCandidate {
    WindowCandidate(
        id: id,
        processIdentifier: processID,
        appName: "Test App",
        bundleIdentifier: "com.example.test",
        title: id,
        frame: frame,
        appIcon: nil,
        axWindow: AXUIElementCreateApplication(processID)
    )
}

private func makeVisibleWindow(
    frame: CGRect,
    layer: Int,
    processID: pid_t = processIdentifier
) -> VisibleWindowSnapshot {
    VisibleWindowSnapshot(
        processIdentifier: processID,
        frame: frame,
        layer: layer
    )
}
