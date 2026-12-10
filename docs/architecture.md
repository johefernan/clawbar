# Architecture

## Data and privilege boundary

- ClawBar is a native macOS menu-bar/Touch Bar client. All displayed host metrics come from the authenticated Gateway `system.info` RPC, not the Mac.
- The WebSocket connection requests exactly `operator.read` and rejects unexpected granted scopes. Remote URLs require `wss://`; plaintext is limited to localhost.
- The only application RPCs are `health`, `status`, `system.info`, and `sessions.list`. No session actions, messaging, shell access, or Gateway configuration writes.
- Ed25519 identity and Gateway credentials live in Keychain. A failed/denied Keychain read throws rather than being mistaken for a missing identity.

## Refresh and settings lifecycle

- Refresh every 30 seconds with a single in-flight fetch. Requests made during a fetch are coalesced into one follow-up; the superseded result is not displayed.
- Each connection/fetch has an explicit 20-second socket-cancellation deadline and a 2 MiB incoming-message limit. These complement URLSession timeouts.
- Shared-token cache includes missing/error results to avoid repeated automatic Keychain prompts. Opening Settings retries a missing/denied shared-token read. Successful credentials remain cached.
- Settings are Swift-owned (`isReleasedWhenClosed = false`). Save clears the secure field and hides the window; the red close button must not release it independently of ARC.
- A new endpoint is persisted only after its supplied token was saved successfully. Old endpoint data is cleared when saving.

## Presentation

- Status and Host are separate paged views. Status excludes host identity/CPU inventory, load, process memory, event-loop detail, and session counts. Host retains live CPU/RAM/disk meters.
- Touch Bar content is drawn on one opaque single-row surface: page counter, native SF Symbol, metric/percentage, and colored bar have non-overlapping regions. Labels use semibold system text, percentages use monospaced digits, and restrained semantic accents identify each metric. No secondary grey text or nested stack can obscure the bar. Unknown percentages show plain text alongside the counter. Full numeric details remain in the menu/tooltips.
- Cache uses green/orange hit-rate colors; context uses blue at low usage; pressure metrics turn orange at 70% and red at 85%. Menu usage glyph bars receive the same colors.
- The menu-bar tooltip includes the last successful update time.
- Touch Bar presentation uses unsupported private DFRFoundation APIs; graceful absence and device-specific rendering still need testing on the target Mac.

## Validation

`bash Scripts/test.sh` compiles a no-network, no-Keychain-access regression executable on macOS. It checks percentage units, malformed/partial metric data, page alignment, URL security rules, and AppKit meter geometry/raster output (including colored fill, counter pixels, and repaint clearing). `bash Scripts/build-app.sh` builds the Intel app. A GitHub Actions macOS workflow runs both after publication.

Neither compilation nor parser tests replace target-Mac checks for Settings Save/close/reopen, Touch Bar layout, dark/light appearance, pairing, and Keychain prompts.
