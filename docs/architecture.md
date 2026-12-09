# Architecture (working notes)

## Process split

- **ClawBar on macOS:** native Touch Bar/menu-bar UI and local Mac metrics.
- **OpenClaw Gateway on Linux:** remote source for Gateway health and read-only session/model summaries. The Mac app must not assume it can inspect Linux host resources directly.
- **Optional Linux host metrics:** the documented Gateway protocol carries node.host.stats from a connected node. Decide whether to add a least-privilege Linux node/sensor for Gateway-host metrics; do not invent a private endpoint or expose an unauthenticated metrics port.

## Gateway client

- Use the documented Gateway WebSocket client protocol and the narrowest read-only operator scope (operator.read) that supports the chosen summary.
- Device pairing/authentication must be completed through the supported Gateway flow. Store any device credential in the macOS Keychain; never put it in source, logs, screenshots, or GitHub Actions.
- Bootstrap health/status and a bounded session roster; refresh at a modest interval and show stale/offline state instead of implying old values are live.
- No session actions, messaging, shell access, or configuration mutation.

## Open implementation questions

- Confirm the Mac's macOS version before selecting the deployment target.
- Verify the exact read RPCs and scopes against the Gateway's advertised methods before implementation.
- Choose whether the initial host metrics view should cover only the Mac (available locally) or also the Linux Gateway (requires a supported stats source).
- Validate the Touch Bar lifecycle and reconnect behavior on the Intel MacBookPro16,1; Linux can run static checks but cannot prove the macOS UI.
