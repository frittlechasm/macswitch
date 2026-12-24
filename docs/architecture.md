# Mac Workspace Switcher Architecture

Architecture reference for the native Swift/AppKit workspace switcher. Keep `docs/architecture.html` in sync, and cite source files and symbols rather than line ranges that drift after edits.

## Summary

Mac Workspace Switcher is a SwiftPM macOS executable that runs as a menu-bar accessory app, registers a persisted Switcher Shortcut, builds a current-workspace window candidate list from public macOS APIs, renders a SwiftUI-hosted overlay in an AppKit panel, and activates the selected window through Accessibility with an app-level fallback.

## Evidence Summary

- `Package.swift` defines the macOS 13 `AppSwitcher` executable target and an `AppSwitcherTests` test target.
- `scripts/build-app-bundle.sh` builds the development app bundle.
- `scripts/run-app-bundle.sh` launches the development app bundle.
- `Sources/AppSwitcher/main.swift` starts an AppKit accessory application.
- `Sources/AppSwitcher/AppDelegate.swift` composes the core services.
- `Sources/AppSwitcher/SwitcherSessionController.swift` builds and displays a switcher session.
- `Sources/AppSwitcher/WindowInventoryService.swift` enumerates Accessibility windows for running apps that own on-screen windows.
- `Sources/AppSwitcher/PublicWorkspaceFilter.swift` uses Core Graphics visible-window state to approximate the active workspace.
- `Tests/AppSwitcherTests/PublicWorkspaceFilterTests.swift` covers elevated-window exclusion, auxiliary-window candidate theft, front-to-back ordering, process isolation, strongest-overlap matching, tie-breaking, deduplication, the overlap threshold, and the inventory process prefilter.
- `Tests/AppSwitcherTests/SwitcherShortcutTests.swift` covers Command-Tab modifier mapping, experimental Settings labeling, event filtering, and exclusion from automatic fallback selection.

## Major Modules

- App shell: starts the AppKit accessory app and wires services through `AppDelegate`.
- Development app bundle: builds the SwiftPM executable, creates `.build/debug/Mac Workspace Switcher.app` with bundle metadata, signs it with the configured local identity, and verifies the completed bundle so macOS Accessibility trust survives rebuilds.
- Bundle launcher: opens the generated `.app` bundle from terminal workflows so Accessibility trust is associated with Mac Workspace Switcher rather than the terminal or shell wrapper.
- Status bar: exposes menu actions for showing the switcher, checking Accessibility permission, opening settings, and quitting.
- Hotkey input: registers ordinary Switcher Shortcuts through Carbon and intercepts Command-Tab/Command-Shift-Tab through a public active Core Graphics event tap.
- Shortcut preferences: persists the selected shortcut in `UserDefaults`, exposes preset selection from the Settings window, and marks Command-Tab as experimental in both the picker and active status.
- Session orchestration: checks permission when a session begins and again immediately before activation, snapshots candidates, filters to current-workspace candidates, renders the overlay, records stage latency, advances selection, and activates or cancels.
- Window inventory: uses `NSWorkspace` and Accessibility to build `WindowCandidate` records. It queries Accessibility only for apps that own an on-screen layer-zero window, because the workspace filter cannot return any other app's windows. A `cannotComplete` AX window-list read is retried once before that app is omitted and a privacy-safe failure is logged.
- Workspace filter: uses `CGWindowListCopyWindowInfo` and the strongest same-process frame overlap as a public-API visibility approximation. Candidates are indexed by process once per snapshot, and each visible window selects its strongest unmatched candidate in one pass without a scored temporary array. Only ordinary layer-zero windows can produce candidates, so elevated windows cannot consume or become candidates.
- Overlay: displays SwiftUI content in a floating borderless AppKit window with a Command-Tab-style system glass material, 130-point app icons, a selected tile inset 2 points inside the icon frame, a shared continuous 31-point corner radius for the selected tile and panel background, consistent 16-point panel padding, a selected-only label, inline duplicate-app window details, and selection state. Label length must not change the fixed app-to-app gap.
- Activation: performs a bounded validation of the selected Accessibility window, then raises/focuses it and activates the owning app. A definitively stale selection performs no activation; indeterminate AX failures preserve the previous activation attempt.
- Diagnostics: writes privacy-safe counts, allowlisted failure stages, deferred-modifier-check commits, numeric error codes, and per-opening overlay latency to the system log without storing history or window content. Stage identifiers, counts, codes, and timing are public and queryable in persisted logs; app names, shortcut names, roles, process identifiers, and unexpected error descriptions remain private.

## Data Model

`WindowCandidate` is the current domain record. It stores process id, app name, bundle id, title, frame, app icon, and the Accessibility window reference.

The selected Switcher Shortcut is stored in `UserDefaults`. There is no database, cache, or migration layer in the current codebase.

## External Integrations

- AppKit for app lifecycle, menu-bar UI, overlay windows, system glass material, screens, and application activation.
- SwiftUI for the overlay content layout, app icons, selected label, and selection ring.
- Carbon for ordinary global hotkey registration and Core Graphics for Command-Tab event interception.
- ApplicationServices Accessibility for permission checks, window discovery, and window focus.
- Core Graphics for visible window-server snapshots used by the workspace filter.

## Key Flow: Switch Window

1. Carbon emits the registered hotkey callback for ordinary shortcuts. For Command-Tab, a public HID-level Core Graphics event tap invokes the callback and consumes the key-down and key-up events.
2. `AppDelegate` forwards the event to `SwitcherSessionController.handleSwitcherShortcut()`.
3. The session controller advances selection synchronously if the overlay is visible, so a modifier release queued behind the press cannot commit the previous selection first; otherwise it starts a new session on the next main-queue turn.
4. A new session checks Accessibility permission, reads the visible window list once, snapshots raw candidates from apps that own a layer-zero window in that list, filters current-workspace candidates against the same list, resets selection, shows the overlay, and logs total, inventory, filtering, and presentation latency. Inventory latency includes the window-list read. For hotkey sessions it schedules a deferred modifier check 50 ms later: if that session is still open and the live session modifier state no longer contains the activation modifier, it commits the selection. This covers a release during inventory, before the modifier monitors existed. The delay is a heuristic that gives shortcut presses queued during inventory an opportunity to advance the selection before the check commits; it does not guarantee every queued event is handled first.
5. Releasing the configured shortcut modifier triggers the flags-changed monitor and selects the current candidate for activation after closing the overlay.
6. The session rechecks Accessibility trust. If permission is no longer granted, it requests the standard macOS prompt and performs no activation.
7. `WindowActivationService` performs a bounded check of the selected Accessibility window role. A definitively stale selection performs no activation. A valid selection, or one whose validation fails for an indeterminate reason such as a transient AX error, continues through the existing activation flow with diagnostics.

## Decisions

- Native Swift/AppKit executable: keeps the prototype close to macOS APIs. The development app-bundle wrapper uses a stable local certificate for realistic Accessibility identity testing across rebuilds, while distribution signing and release packaging are still not defined.
- Current switcher interaction model: manual validation on 2026-06-28 found opening, cycling, cancellation, and activation working as expected for the prototype.
- Public-API workspace approximation: avoids private Space APIs. Manual validation on 2026-06-28 found filtering working as expected, but exact Space membership may still be imperfect across future macOS behavior changes.
- Layer-zero candidate eligibility: only ordinary Core Graphics layer-zero windows are matched and returned. Elevated windows are ignored before AX candidate matching. This removes browser Picture-in-Picture and other floating windows without letting auxiliary windows steal an app's ordinary candidate.
- Transient inventory retry: an AX window-list read that returns `cannotComplete` is retried once with the existing 0.25-second messaging timeout. A second failure, or any non-transient failure, omits that app from the snapshot and records the numeric AX error with private app context.
- Activation-time stale-window handling: the v0.1.0 session keeps its initial candidate snapshot while visible. After the overlay closes, the activation service checks the AX window role with a temporary 0.25-second messaging timeout, then restores the default timeout before activation. A definitively stale element produces a privacy-safe diagnostic with its AX error and no activation attempt. Indeterminate AX failures are logged and preserve the previous activation behavior. Because the window can close after validation, the no-activation outcome is best-effort; live candidate removal is deferred.
- Session-boundary permission handling: Accessibility trust is checked when a session begins and again after the overlay closes but before activation. If permission was removed during the session, the app requests the standard macOS prompt, logs a privacy-safe diagnostic, and performs no activation. Continuous monitoring, custom alerts, and automatic System Settings navigation are deferred. A narrow permission-change race remains after the final check.
- Production overlay latency measurement: every successful overlay opening uses monotonic system uptime to log total request-to-`show()` return latency plus inventory, filtering, and the synchronous overlay `show()` call. The total also includes main-queue dispatch and session orchestration, so the stage values do not necessarily add up to it. The metric does not measure compositor latency. A dedicated default-level unified logger makes only these four numeric measurements public and queryable. The instrumentation is unconditional, retains no history or window content, and must remain enabled through the first production rollout. A performance target will be chosen only after rollout measurements exist.
- Structured reliability diagnostics: a closed stage allowlist records inventory, permission, activation, and hotkey failures at the persistent error level,
  including AX messaging-timeout setup and reset failures. Stage identifiers and optional numeric AX/OSStatus codes are public;
  descriptive context, including application names on timeout failures, is explicitly private.
  Candidate counts and deferred-modifier-check commits are public at the default persistent level;
  a deferred commit records that the recovery path ran, not when the release happened.
  Ordinary lifecycle/status messages retain the existing diagnostic path. No logs are uploaded or stored separately by the app.
- Preset-based Switcher Shortcut configuration: keeps hotkey changes simple. Ordinary shortcuts use Carbon. Command-Tab and Command-Shift-Tab use a public active Core Graphics event tap that consumes matching events and supports forward and reverse selection. Settings labels Command-Tab as experimental and explains that event-tap behavior may vary by macOS version. Event-tap creation failure keeps the current shortcut and directs the user to an alternate preset or the Option-Tab reset.
- Service-per-responsibility composition: keeps the prototype simple. Dependency injection remains manual, while the workspace filter exposes a snapshot-based internal seam for deterministic tests.

## Verification

- Run `swift build` for the production target.
- Run `scripts/test.sh` for SwiftPM tests. It uses the toolchain's native test runner under full Xcode and supplies the selected Command Line Tools framework paths when `xctest` is unavailable.

## Gaps and Risks

- Space membership is approximate by API design; manually validated behavior is working as expected, but future macOS, fullscreen, Stage Manager, and multi-display changes remain regression risks.
- Automated coverage protects workspace filtering and Command-Tab mapping/filtering; event-tap creation, inventory retry, hotkey registration outcomes, session transitions, and activation boundaries remain untested.
- Command-Tab interception uses a public HID-level Core Graphics event tap. Creation succeeds in the signed development bundle with Accessibility permission, but physical-key validation against the built-in macOS switcher remains required, and behavior may vary across macOS releases.
- Switcher Shortcut choices are preset-based rather than free-form key capture.
- The overlay currently caps visible candidates at seven and keeps the selection centered as the visible slice changes, but it has no overflow count or scrollbar affordance.
- There is no signed/notarized release app bundle, entitlement review, hardened runtime configuration, or distribution packaging path yet.
- Local self-signed development certificates are machine-specific. Other development machines must create their own identity or set `CODESIGN_IDENTITY` to an available Apple Development identity.

## Recommendations

- Expand SwiftPM coverage to inventory retry, session transitions, and activation boundaries.
- Add free-form shortcut capture only if preset shortcuts are too limiting in manual use.
- Replace local development signing with a Developer ID or other distribution signing and notarization path before public distribution.
- Keep Spaces, fullscreen apps, Stage Manager, multi-display setups, Chrome and Helium Picture-in-Picture, Terminal, and Finder in the manual regression matrix.
- Add overlay overflow handling for more than seven candidates.
