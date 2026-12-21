#!/bin/bash
# Installs or updates AI Usage Monitor from the latest GitHub release.
#   curl -fsSL https://raw.githubusercontent.com/NyuTartaros/ai-usage-monitor/main/install.sh | bash
# Remove it with:
#   curl -fsSL https://raw.githubusercontent.com/NyuTartaros/ai-usage-monitor/main/install.sh | bash -s -- --uninstall
set -euo pipefail

REPO="NyuTartaros/ai-usage-monitor"
APP="AIUsageMonitor.app"
BINARY="AIUsageMonitor.app/Contents/MacOS/AIUsageMonitor"

fail() { echo "Error: $*" >&2; exit 1; }

main() {
  [ "$(uname -s)" = Darwin ] || fail "this app runs on macOS only"
  [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "macOS 14 or later is required"

  if [ "${1:-}" = --uninstall ]; then
    pkill -f "$BINARY" || true
    rm -rf "/Applications/$APP" "$HOME/Applications/$APP" "$HOME/Library/Application Support/AIUsageMonitor"
    defaults delete io.github.ai-usage-monitor >/dev/null 2>&1 || true
    echo "AI Usage Monitor was removed."
    return
  fi

  local dest=/Applications base="https://github.com/$REPO/releases/latest/download"
  [ -w "$dest" ] || { dest="$HOME/Applications"; mkdir -p "$dest"; }
  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT

  echo "Downloading AI Usage Monitor..."
  curl -fsSL "$base/AIUsageMonitor.zip" -o "$TMP/AIUsageMonitor.zip" || fail "download failed"
  curl -fsSL "$base/AIUsageMonitor.zip.sha256" -o "$TMP/AIUsageMonitor.zip.sha256" || fail "download failed"
  (cd "$TMP" && shasum -a 256 -c AIUsageMonitor.zip.sha256 >/dev/null) || fail "the download is damaged, please try again"
  ditto -x -k "$TMP/AIUsageMonitor.zip" "$TMP/app"
  codesign --verify --strict "$TMP/app/$APP" || fail "the app failed its integrity check"

  if pkill -f "$BINARY"; then sleep 1; fi
  rm -rf "${dest:?}/$APP"
  mv "$TMP/app/$APP" "$dest/"
  open "$dest/$APP"
  echo "Installed to $dest/$APP. Look for the gauge icon in the menu bar."
}

main "$@"
