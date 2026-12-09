# ClawBar

An open-source macOS Touch Bar and menu-bar companion for OpenClaw. ClawBar is intended to show a compact, read-only view of the OpenClaw Gateway and its host from a MacBook Pro with a Touch Bar.

## Planned MVP

- Gateway connection/health and stale-data indication.
- Active session and queue summary, plus the current model where available.
- Local Mac CPU, memory, disk, and uptime metrics.
- Optional Gateway-host metrics if a read-only Linux host-stats source is configured.
- A Touch Bar status layer and a small menu-bar settings/status menu.
- Intel-compatible build and validation on the 2019 MacBook Pro 16-inch (`MacBookPro16,1`).

## Security and scope

- Read-only: ClawBar will not start, stop, steer, or modify OpenClaw sessions.
- Connect through OpenClaw's documented Gateway protocol; use device pairing/authentication rather than embedding credentials.
- Never commit Gateway tokens, private keys, or machine-specific configuration.
- The app runs on macOS; the Gateway and the metrics source remain on Linux.

## Status

Project bootstrap only. The app is not yet implemented or ready to install. The Gateway WebSocket client, least-privilege authentication, and host-metrics path still need implementation and validation.

## Development

Development and the first build/test cycle will be done with the target Intel MacBook Pro. The Linux Gateway is the remote data source, not the app build host.

## License

MIT. See [LICENSE](LICENSE).
