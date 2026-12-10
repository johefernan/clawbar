# ClawBar

An open-source macOS Touch Bar and menu-bar companion for OpenClaw. ClawBar is intended to show a compact, read-only view of the OpenClaw Gateway and its host from a MacBook Pro with a Touch Bar.

## Features

- Gateway connection/health and stale-data indication.
- Recent-session model and usage details where returned by the Gateway.
- Gateway-host CPU/RAM/disk usage via read-only `system.info`; concise Status with RAM, Host Disk, uptime, and available session details.
- Additional OpenClaw runtime and session context from the Gateway `status` RPC.
- A paged Touch Bar summary with **Status** for full session/runtime details and **Host** to leave Status and show only Gateway-host CPU, RAM, and disk usage with colored progress bars; matching host-only and refresh choices are available in the menu-bar menu.
- A custom monochrome claw mark for the menu-bar button, rendered as a template image so macOS adapts it to light and dark appearances.
- Intel build targeting the 2019 MacBook Pro 16-inch (`MacBookPro16,1`); latest-change validation remains a release step.

## Security and scope

- Read-only: ClawBar will not start, stop, steer, modify OpenClaw sessions, or change Gateway configuration.
- Connect through OpenClaw's documented Gateway protocol using a persistent Ed25519 device identity; request only operator.read. Device private key, shared Gateway token, and issued device token are stored in macOS Keychain.
- Never commit Gateway tokens, private keys, or machine-specific configuration.
- Host metrics are fetched from the OpenClaw Gateway host over its authenticated WebSocket; ClawBar does not present MacBook resource metrics as Gateway metrics. Fields not supplied by the Gateway are omitted.

## Status

This is a source prototype. Earlier revisions have been built and visually tested by the maintainer on a Mac; each new revision still needs macOS build and target-device validation. It includes a menu-bar configuration UI with an adaptive template claw icon, a read-only Gateway WebSocket client requesting `operator.read`, Keychain token storage, paged Gateway-host metrics from `system.info`, and `/status`-style runtime/session details (model, token/cache usage, cost, context, and compactions when returned by the Gateway). The Touch Bar **Status** action refreshes detailed status; **Host** exits that view and shows only CPU, RAM, and disk usage with colored progress bars. Up/down buttons page the current view. Touch Bar meters include numeric details and page position; unknown percentages remain text rather than implying zero usage. Boundary navigation is disabled, and the menu tooltip shows the last successful update time. Session details follow the most recent Gateway session row, not necessarily the conversation you are viewing elsewhere. Settings persistence, Keychain behavior, and Touch Bar appearance still need regression testing on the target Mac.

## Build and test

On the Intel Mac, run `bash Scripts/build-app.sh`, then open `.build/ClawBar.app`. Configure a Gateway WebSocket URL and shared token from the ClawBar menu. The first connection signs the Gateway challenge with a persistent Ed25519 device identity and may require pairing approval on the Gateway host (`openclaw devices list`, then `openclaw devices approve <requestId>`); later connections use the issued device token. Device identity and tokens are stored in macOS Keychain. Remote endpoints must use `wss://`; plaintext `ws://` is restricted to localhost. The Linux Gateway is a remote data source, not the app build host.

The persistent Touch Bar presentation relies on the private DFRFoundation Touch Bar API used by the reference TouchBar Layers project. This API is unsupported and may change across macOS releases; ClawBar must handle its absence without disrupting the normal Touch Bar. This prototype is not intended for Mac App Store distribution.

## Regression checks

Run `bash Scripts/test.sh` on macOS for deterministic parser, percentage, page-alignment, and URL-security checks. These tests do not connect to a Gateway or read/write Keychain. The included GitHub Actions workflow runs tests and an Intel app build after publication.

Manual checks before a release:

- Save Settings, reopen it, use the red close button, and reopen again; ClawBar should remain running.
- Save a different endpoint while a refresh is active; old data must not replace the new endpoint view.
- Check dark/light menu appearance and two-line meters on the real Touch Bar.
- Verify missing/denied Keychain access does not repeatedly prompt on timer refreshes.
- Stop or stall the Gateway and confirm the UI eventually reports failure and can refresh again.

Linux checks only cover diff and shell syntax, not Swift compilation or UI behavior.

## License

MIT. See [LICENSE](LICENSE).
