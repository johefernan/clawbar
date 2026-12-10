#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Swift regression tests require macOS (Foundation, Security, CryptoKit)." >&2
  exit 2
fi
mkdir -p "$ROOT/.build/tests"
swiftc -parse-as-library -framework Security -framework CryptoKit \
  "$ROOT/Sources/ClawBar/GatewayClient.swift" \
  "$ROOT/Sources/ClawBar/DeviceIdentity.swift" \
  "$ROOT/Sources/ClawBar/KeychainStore.swift" \
  "$ROOT/Tests/RegressionTests.swift" \
  -o "$ROOT/.build/tests/regressions"
"$ROOT/.build/tests/regressions"
