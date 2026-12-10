# ClawBar

An open-source macOS Touch Bar and menu-bar companion for OpenClaw. ClawBar is intended to show a compact, read-only view of the OpenClaw Gateway and its host from a MacBook Pro with a Touch Bar.

## Planned MVP

- Gateway connection/health and stale-data indication.
- Active session and queue summary, plus the current model where available.
- Gateway-host machine identity, OS, CPU, load, RAM, disk, process/runtime uptime, and event-loop health via the read-only `system.info` RPC.
- Additional OpenClaw runtime and session context from the Gateway `status` RPC.
- A paged Touch Bar summary with **Status** for full session/runtime details and **Host** to leave Status and show only Gateway-host CPU, RAM, and disk usage with colored progress bars; matching host-only and refresh choices are available in the menu-bar menu.
- A custom monochrome claw mark for the menu-bar button, rendered as a template image so macOS adapts it to light and dark appearances.
- Intel-compatible build and validation on the 2019 MacBook Pro 16-inch (`MacBookPro16,1`).

## Security and scope

- Read-only: ClawBar will not start, stop, steer, modify OpenClaw sessions, or change Gateway configuration.
- Connect through OpenClaw's documented Gateway protocol using a persistent Ed25519 device identity; request only operator.read. Device private key, shared Gateway token, and issued device token are stored in macOS Keychain.
- Never commit Gateway tokens, private keys, or machine-specific configuration.
- Host metrics are fetched from the OpenClaw Gateway host over its authenticated WebSocket; ClawBar does not present MacBook resource metrics as Gateway metrics. Fields not supplied by the Gateway are omitted.

## Status

A source prototype is present, but it has not yet been compiled or tested on macOS. It includes a menu-bar configuration UI with an adaptive template claw icon, a read-only Gateway WebSocket client requesting `operator.read`, Keychain token storage, paged Gateway-host metrics from `system.info`, and `/status`-style runtime/session details (model, token/cache usage, cost, context, and compactions when returned by the Gateway). The Touch Bar **Status** action refreshes detailed status; **Host** exits that view and shows only CPU, RAM, and disk usage with colored progress bars. Up/down buttons page the current view. Menu-bar persistence, icon appearance, and Touch Bar behavior still need validation on the target Mac.

## Build and test

On the Intel Mac, run `bash Scripts/build-app.sh`, then open `.build/ClawBar.app`. Configure a Gateway WebSocket URL and shared token from the ClawBar menu. The first connection signs the Gateway challenge with a persistent Ed25519 device identity and may require pairing approval on the Gateway host (`openclaw devices list`, then `openclaw devices approve <requestId>`); later connections use the issued device token. Device identity and tokens are stored in macOS Keychain. Remote endpoints must use `wss://`; plaintext `ws://` is restricted to localhost. The Linux Gateway is a remote data source, not the app build host.

The persistent Touch Bar presentation relies on the private DFRFoundation Touch Bar API used by the reference TouchBar Layers project. This API is unsupported and may change across macOS releases; ClawBar must handle its absence without disrupting the normal Touch Bar. This prototype is not intended for Mac App Store distribution.

## License

MIT. See [LICENSE](LICENSE).
