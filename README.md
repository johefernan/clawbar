# ClawBar

An open-source macOS Touch Bar and menu-bar companion for OpenClaw. ClawBar is intended to show a compact, read-only view of the OpenClaw Gateway and its host from a MacBook Pro with a Touch Bar.

See [CHANGELOG.md](CHANGELOG.md) for recent changes.

## Features

- Gateway connection/health and stale-data indication.
- Recent-session model and usage details where returned by the Gateway.
- Gateway-host CPU/RAM/disk usage via read-only `system.info`; concise Status with RAM, Host Disk, uptime, and available session details.
- Additional OpenClaw runtime and session context from the Gateway `status` RPC.
- A paged Touch Bar summary with **Status** for full session/runtime details and **Host** to leave Status and show only Gateway-host CPU, RAM, and disk usage with colored progress bars and native per-metric SF Symbols; matching host-only and refresh choices are available in the menu-bar menu.
- Separate right-aligned brightness (yellow sun) and audio (blue speaker) buttons open native Touch Bar popovers. Each menu includes a continuous slider and low/high icon buttons for 5% steps; audio also includes mute (red when muted). Use the native close button to return to the status row. **Settings…** remembers **Brightness** and **Volume** visibility; Volume includes mute, with no separate mute preference. Menus start collapsed, and the old shared expansion preference is no longer used.
- Controller toggles update the existing Touch Bar in place with a short AppKit fade rather than dismissing and presenting the whole bar. Reduce Motion disables the fade. This is a custom transition, not Apple's private Control Strip animation; smoothness still needs on-device verification.
- A custom monochrome claw mark for the menu-bar button, rendered as a template image so macOS adapts it to light and dark appearances.
- Intel build targeting the 2019 MacBook Pro 16-inch (`MacBookPro16,1`); latest-change validation remains a release step.

## Security and scope

- OpenClaw access is read-only: ClawBar will not start, stop, or steer sessions, or change Gateway configuration. The optional Touch Bar controls change local display brightness and system output volume/mute.
- Connect through OpenClaw's documented Gateway protocol using a persistent Ed25519 device identity; request only operator.read. Device private key, shared Gateway token, and issued device token are stored in macOS Keychain.
- Never commit Gateway tokens, private keys, or machine-specific configuration.
- Host metrics are fetched from the OpenClaw Gateway host over its authenticated WebSocket; ClawBar does not present MacBook resource metrics as Gateway metrics. Fields not supplied by the Gateway are omitted.

## Status

ClawBar has been **compiled and tested on the target Intel MacBook Pro with a Touch Bar** (`MacBookPro16,1`). It is a working source-built app under active development, not an untested concept.

- **Automated validation:** [macOS CI for `8d83ab8`](https://github.com/johefernan/clawbar/actions/runs/48475883388) passed the regression checks and Intel app build.
- **On-device testing:** the maintainer has tested Gateway connectivity, menu-bar information, and Touch Bar presentation. Real-device feedback continues to guide visual fixes.
- **Current follow-up:** the latest Touch Bar layout repair (colored meters, visible page counters, and icon-only branding) still needs its own macOS build and on-device verification. Settings Save/close/reopen and Keychain prompt behavior also remain regression-test priorities; earlier successful builds do not establish that these issues are resolved.

**Status** shows concise Gateway-host metrics and available runtime/session details; **Host** switches to Gateway-host CPU, RAM, and disk meters. Up/down buttons page the current view. Metrics with known percentages use colored bars; unavailable percentages remain text rather than implying zero usage. Full numeric details are available in the menu. Session details follow the Gateway's most recent session, which may not be the conversation currently open in another client.

Persistent Touch Bar presentation uses the **unsupported private DFRFoundation API**; built-in display brightness uses the private DisplayServices API. Both may behave differently across macOS releases. ClawBar is source-built and is not notarized or intended for Mac App Store distribution.

## Build and test

### Requirements

- An **Intel Mac running macOS 13 or later**; a MacBook Pro with a Touch Bar is required to test Touch Bar presentation. The build script targets `x86_64`.
- Xcode Command Line Tools (`xcode-select --install`), including the Swift compiler and macOS SDK.
- A reachable OpenClaw Gateway and its shared authentication token for live testing. Automated regression checks do not need a Gateway or token.

### Build and launch

From your local ClawBar checkout on the Mac:

```bash
cd /path/to/clawbar
bash Scripts/test.sh
bash Scripts/build-app.sh
open .build/ClawBar.app
```

The build script compiles the Intel app and ad-hoc signs `.build/ClawBar.app`. Quit any already-running copy before opening a rebuilt version. To install it, quit ClawBar, copy the app bundle into `/Applications`, and launch that copy instead. No Swift package dependency installation is required.

### Connect to OpenClaw

1. Open **Settings** from the ClawBar menu-bar menu.
2. Enter the Gateway WebSocket URL and shared token, then choose **Save and connect**. Remote connections require `wss://`; plaintext `ws://` is allowed only for localhost (for example, `ws://127.0.0.1:18789` when the Gateway is on the same Mac or reached through a local tunnel).
3. If the Gateway requires device pairing, review and approve the request **on the Gateway host**:

   ```bash
   openclaw devices list
   openclaw devices approve <requestId>
   ```

   Approve only the request belonging to your ClawBar installation. Subsequent connections use the issued device token.
4. Check the menu-bar status, then use **Status**, **Host**, and the page arrows on the Touch Bar to verify live information.

ClawBar stores its persistent Ed25519 identity and authentication tokens in macOS Keychain and requests only `operator.read`. Never put tokens in source files or shell commands. The Gateway may run on Linux, but the app and AppKit tests must be built and run on macOS.

### After making changes

Run `bash Scripts/test.sh` and `bash Scripts/build-app.sh` again, then relaunch the rebuilt app. [GitHub Actions](https://github.com/johefernan/clawbar/actions) runs both scripts for pushes and pull requests. A successful CI run confirms automated checks and compilation, not physical Touch Bar rendering or Keychain/Settings behavior; use the manual checklist below before a release.

## Regression checks

Run `bash Scripts/test.sh` on macOS for deterministic parser, percentage, page-alignment, URL-security, and AppKit meter geometry/raster checks. These tests do not connect to a Gateway or read/write Keychain. The included GitHub Actions workflow runs tests and an Intel app build after publication.

Manual checks before a release:

- Save Settings, reopen it, use the red close button, and reopen again; ClawBar should remain running.
- Save a different endpoint while a refresh is active; old data must not replace the new endpoint view.
- Check dark/light menu appearance, single-row meters, visible page counters, low/high brightness and volume icon buttons, and mute on the real Touch Bar.
- Confirm separate sun and speaker buttons appear at the right margin, each opens only its own native popover, and its close button returns to the unchanged status/page selection. Audio must include mute; brightness must not. Relaunch starts with both menus collapsed.
- Open/close both popovers repeatedly, switch between them, and change Settings while a menu is open: the status/page must not reset and hidden controllers must close. Check native transitions on the physical Touch Bar, including with Reduce Motion enabled. Settings must contain only Brightness and Volume; disabling Volume must also hide mute.
- Toggle each Touch Bar controller in **Settings…** and confirm it appears/disappears immediately and the choice persists after relaunch.
- Confirm dimmer/brighter and quieter/louder buttons change values by 5% per tap, sliders adjust continuously across their full range, and both input methods stay synchronized. Check external hardware-key changes, unavailable devices, bounds, and the red muted state. Brightness affects the supported built-in display; audio affects the selected output.
- Verify missing/denied Keychain access does not repeatedly prompt on timer refreshes.
- Stop or stall the Gateway and confirm the UI eventually reports failure and can refresh again.

Linux checks only cover diff and shell syntax, not Swift compilation or UI behavior.

## License

MIT. See [LICENSE](LICENSE).
