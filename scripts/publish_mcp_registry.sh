#!/usr/bin/env bash
# Validate/publish the Sugar Tasks + Memory MCP Registry manifests.
#
# No credentials or tokens are stored here. Publishing expects an authenticated
# mcp-publisher session (`mcp-publisher login github`, or `github-oidc` in CI)
# and a released PyPI package version matching the manifest.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PUBLISHER="${MCP_PUBLISHER_BIN:-mcp-publisher}"
WHICH="${1:-all}"
MODE="${2:-validate}"

case "$WHICH" in
  tasks) MANIFESTS=("$ROOT/.mcp/server-tasks.json") ;;
  memory) MANIFESTS=("$ROOT/.mcp/server-memory.json") ;;
  all) MANIFESTS=("$ROOT/.mcp/server-tasks.json" "$ROOT/.mcp/server-memory.json") ;;
  *) echo "usage: $0 [all|tasks|memory] [validate|publish]" >&2; exit 2 ;;
esac

case "$MODE" in
  validate|publish) ;;
  *) echo "usage: $0 [all|tasks|memory] [validate|publish]" >&2; exit 2 ;;
esac

command -v "$PUBLISHER" >/dev/null 2>&1 || {
  echo "mcp-publisher not found; install the official CLI (see docs/mcp-registry.md)." >&2
  exit 1
}

for manifest in "${MANIFESTS[@]}"; do
  echo "==> Validating $manifest"
  "$PUBLISHER" validate "$manifest"
done

if [[ "$MODE" == "publish" ]]; then
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT
  for manifest in "${MANIFESTS[@]}"; do
    echo "==> Publishing $manifest"
    cp "$manifest" "$tmpdir/server.json"
    (cd "$tmpdir" && "$PUBLISHER" publish)
  done
fi
