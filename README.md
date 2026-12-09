# ClawBar

An open-source macOS Touch Bar and menu-bar companion for OpenClaw. ClawBar is intended to show a compact, read-only view of the OpenClaw Gateway and its host from a MacBook Pro with a Touch Bar.

## Planned MVP

- Gateway connection/health and stale-data indication.
- Active session and queue summary, plus the current model where available.
- Local Mac processor count, installed RAM, available disk, and uptime; CPU utilization is a follow-up item.
- Optional Gateway-host metrics if a read-only Linux host-stats source is configured.
- A Touch Bar status layer and a small menu-bar settings/status menu.
- Intel-compatible build and validation on the 2019 MacBook Pro 16-inch (`MacBookPro16,1`).

## Security and scope

- Read-only: ClawBar will not start, stop, steer, or modify OpenClaw sessions.
- Connect through OpenClaw's documented Gateway protocol using a persistent Ed25519 device identity; request only operator.read. Device private key, shared Gateway token, and issued device token are stored in macOS Keychain.
- Never commit Gateway tokens, private keys, or machine-specific configuration.
- The app runs on macOS and reads its own local host inventory. OpenClaw Gateway status comes remotely from Linux; separate Linux-host metrics require a supported stats source.

## Status

A first source prototype is now present, but it has not yet been compiled or tested on macOS. It includes a menu-bar configuration UI, a read-only Gateway WebSocket client requesting operator.read, Keychain token storage, and local Mac processor/RAM/disk/uptime inventory. Gateway connection and Touch Bar behavior still need validation on the target Mac.

## Build and test

On the Intel Mac, run `bash Scripts/build-app.sh`, then open `.build/ClawBar.app`. Configure a Gateway WebSocket URL and shared token from the ClawBar menu. The first connection signs the Gateway challenge with a persistent Ed25519 device identity and may require pairing approval on the Gateway host (`openclaw devices list`, then `openclaw devices approve <requestId>`); later connections use the issued device token. Device identity and tokens are stored in macOS Keychain. Remote endpoints must use `wss://`; plaintext `ws://` is restricted to localhost. The Linux Gateway is a remote data source, not the app build host.

The persistent Touch Bar presentation relies on the private DFRFoundation Touch Bar API used by the reference TouchBar Layers project. This API is unsupported and may change across macOS releases; ClawBar must handle its absence without disrupting the normal Touch Bar. This prototype is not intended for Mac App Store distribution.

## License

MIT. See [LICENSE](LICENSE).
