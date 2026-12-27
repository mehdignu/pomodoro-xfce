#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
BIN_PATH="$INSTALL_DIR/pomodoro-xfce"

# Locate Blood compiler
if command -v blood >/dev/null 2>&1; then
    BLOOD_BIN="$(command -v blood)"
elif [ -x "$HOME/.blood/bin/blood" ]; then
    BLOOD_BIN="$HOME/.blood/bin/blood"
else
    echo "error: Blood compiler not found." >&2
    echo "Install it from https://blood-lang.org (verifies SHA-256 checksums):" >&2
    echo "  curl -fsSL https://blood-lang.org/install.sh | sh" >&2
    echo "  export PATH=\"\$HOME/.blood/bin:\$PATH\"" >&2
    exit 1
fi

# Verify Clang 16+ (required by Blood for native Linux builds)
if ! command -v clang >/dev/null 2>&1 && [ -z "${BLOOD_CC:-}" ]; then
    echo "error: clang not found. Blood requires Clang 16+ to link native binaries." >&2
    echo "On Debian/Ubuntu, install it with:" >&2
    echo "  sudo apt install clang lld" >&2
    exit 1
fi

mkdir -p "$INSTALL_DIR"

# Refuse overwriting a symlink at the destination binary path.
if [ -L "$BIN_PATH" ]; then
    echo "error: refusing to overwrite symlink at $BIN_PATH" >&2
    exit 1
fi

STAGE_BIN="$(mktemp "$INSTALL_DIR/.pomodoro-xfce.XXXXXX")"
trap 'rm -f "$STAGE_BIN"' EXIT

echo "==> Checking, linting, and testing pomodoro-xfce..."
(
    cd "$REPO_ROOT"
    "$BLOOD_BIN" check
    "$BLOOD_BIN" lint
    "$BLOOD_BIN" test
    echo "==> Building release binary -> $BIN_PATH"
    "$BLOOD_BIN" build --release -o "$STAGE_BIN"
)

chmod 0755 "$STAGE_BIN"
mv -f "$STAGE_BIN" "$BIN_PATH"
trap - EXIT

# Keep newly created config directories/files owner-only.
(umask 077 && "$BIN_PATH" config init)

# Auto-detect an existing XFCE GenMon plugin pointing at pomodoro-xfce for instant refresh.
PANEL_DIR="$HOME/.config/xfce4/panel"
DETECTED_GENMON=""
if [ -d "$PANEL_DIR" ]; then
    for rc in "$PANEL_DIR"/genmon-*.rc; do
        if [ ! -f "$rc" ] || [ -L "$rc" ]; then
            continue
        fi
        if grep -Fq -- "pomodoro-xfce" "$rc" 2>/dev/null; then
            CANDIDATE="$(basename -- "$rc" .rc)"
            if [[ "$CANDIDATE" =~ ^genmon-[0-9]+$ ]]; then
                DETECTED_GENMON="$CANDIDATE"
                break
            fi
        fi
    done
fi

if [ -n "$DETECTED_GENMON" ]; then
    "$BIN_PATH" config set genmon-id "$DETECTED_GENMON" >/dev/null
    echo "==> Configured instant panel refresh for $DETECTED_GENMON"
fi

echo ""
echo "Installed: $BIN_PATH"
"$BIN_PATH" version

if [ -z "$DETECTED_GENMON" ]; then
    cat <<EOF

Next steps to add the widget to your XFCE panel:
  1. Right-click your XFCE panel -> Panel -> Add New Items...
  2. Add "Generic Monitor" (package: xfce4-genmon-plugin).
  3. Right-click the new Generic Monitor -> Properties:
       Command:    $BIN_PATH render
       Label:      (unchecked)
       Period (s): 1.00
  4. (Optional) Re-run this script once added to auto-enable 0ms instant click refresh!
EOF
fi
