import CoreGraphics

struct VisibleWindowSnapshot {
    let processIdentifier: pid_t
    let frame: CGRect
    let layer: Int
}

final class PublicWorkspaceFilter {
    /// Returns the processes that own an ordinary layer-zero visible window. `filter` can only return
    /// candidates from these processes, so inventory can skip Accessibility queries for every other app.
    func candidateProcessIdentifiers(in visibleWindows: [VisibleWindowSnapshot]) -> Set<pid_t> {
        Set(visibleWindows.filter { $0.layer == 0 }.map(\.processIdentifier))
    }

    /// Keeps candidates that appear in the public on-screen window list, ordered front-to-back.
    /// Matches only ordinary layer-zero windows so elevated windows cannot hide or become candidates.
    func filter(
        _ candidates: [WindowCandidate],
        visibleWindows: [VisibleWindowSnapshot]
    ) -> [WindowCandidate] {
        let candidateIndexesByProcessIdentifier = Dictionary(
            grouping: candidates.indices,
            by: { candidates[$0].processIdentifier }
        )
        var matchedCandidateIndexes = Set<Int>()

        return visibleWindows.compactMap { visibleWindow in
            guard visibleWindow.layer == 0 else {
                return nil
            }

            guard let candidateIndexes = candidateIndexesByProcessIdentifier[visibleWindow.processIdentifier] else {
                return nil
            }

            guard let candidateIndex = bestCandidateIndex(
                for: visibleWindow,
                candidates: candidates,
                candidateIndexes: candidateIndexes,
                excluding: matchedCandidateIndexes
            ) else {
                return nil
            }

            matchedCandidateIndexes.insert(candidateIndex)
            return candidates[candidateIndex]
        }
    }

    /// Reads the current workspace's visible windows from Core Graphics window-server metadata.
    func currentVisibleWindows() -> [VisibleWindowSnapshot] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        return windowInfo.compactMap { info in
            guard
                let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                let layer = info[kCGWindowLayer as String] as? Int
            else {
                return nil
            }

            let frame = CGRect(
                x: bounds["X"] ?? 0,
                y: bounds["Y"] ?? 0,
                width: bounds["Width"] ?? 0,
                height: bounds["Height"] ?? 0
            )

            guard !frame.isEmpty else {
                return nil
            }

            return VisibleWindowSnapshot(
                processIdentifier: ownerPID,
                frame: frame,
                layer: layer
            )
        }
    }

    /// Chooses the unmatched AX candidate whose frame most closely matches the Core Graphics window.
    private func bestCandidateIndex(
        for visibleWindow: VisibleWindowSnapshot,
        candidates: [WindowCandidate],
        candidateIndexes: [Int],
        excluding matchedCandidateIndexes: Set<Int>
    ) -> Int? {
        var bestMatch: (index: Int, score: CGFloat)?

        for index in candidateIndexes {
            guard !matchedCandidateIndexes.contains(index) else {
                continue
            }

            guard let score = matchScore(
                candidate: candidates[index],
                visibleWindow: visibleWindow
            ) else {
                continue
            }

            if let currentBest = bestMatch, score <= currentBest.score {
                continue
            }
            bestMatch = (index, score)
        }

        return bestMatch?.index
    }

    /// Scores same-process windows using intersection over union so containment cannot dominate.
    private func matchScore(
        candidate: WindowCandidate,
        visibleWindow: VisibleWindowSnapshot
    ) -> CGFloat? {
        guard candidate.processIdentifier == visibleWindow.processIdentifier else {
            return nil
        }

        let intersection = candidate.frame.intersection(visibleWindow.frame)
        guard !intersection.isNull, !intersection.isEmpty else {
            return nil
        }

        let candidateArea = candidate.frame.width * candidate.frame.height
        let visibleWindowArea = visibleWindow.frame.width * visibleWindow.frame.height
        let intersectionArea = intersection.width * intersection.height
        let unionArea = candidateArea + visibleWindowArea - intersectionArea

        guard unionArea > 0 else {
            return nil
        }

        let score = intersectionArea / unionArea
        return score > 0.5 ? score : nil
    }
}
