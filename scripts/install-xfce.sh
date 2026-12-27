#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
BIN_PATH="$INSTALL_DIR/pomodoro-xfce"
UI_BIN_PATH="$INSTALL_DIR/pomodoro-xfce-ui"
APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP_PATH="$APPS_DIR/pomodoro-xfce.desktop"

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

mkdir -p "$INSTALL_DIR" "$APPS_DIR"

# Refuse overwriting symlinks at destination paths.
for dst in "$BIN_PATH" "$UI_BIN_PATH" "$DESKTOP_PATH"; do
    if [ -L "$dst" ]; then
        echo "error: refusing to overwrite symlink at $dst" >&2
        exit 1
    fi
done

STAGE_BIN="$(mktemp "$INSTALL_DIR/.pomodoro-xfce.XXXXXX")"
STAGE_UI="$(mktemp "$INSTALL_DIR/.pomodoro-xfce-ui.XXXXXX")"
STAGE_DESKTOP="$(mktemp "$APPS_DIR/.pomodoro-xfce.desktop.XXXXXX")"
trap 'rm -f -- "$STAGE_BIN" "$STAGE_UI" "$STAGE_DESKTOP"' EXIT

echo "==> Checking, linting, and testing pomodoro-xfce..."
(
    cd "$REPO_ROOT"
    "$BLOOD_BIN" check
    "$BLOOD_BIN" lint
    "$BLOOD_BIN" test
    if command -v python3 >/dev/null 2>&1; then
        python3 -m unittest discover -s ui -p 'test_*.py'
    fi
    echo "==> Building release binary -> $BIN_PATH"
    "$BLOOD_BIN" build --release -o "$STAGE_BIN"
)

chmod 0755 "$STAGE_BIN"
mv -f -- "$STAGE_BIN" "$BIN_PATH"

cp -- "$REPO_ROOT/ui/pomodoro-xfce-ui" "$STAGE_UI"
chmod 0755 "$STAGE_UI"
mv -f -- "$STAGE_UI" "$UI_BIN_PATH"

# Escape desktop Exec path per Freedesktop Desktop Entry Specification.
if [[ "$UI_BIN_PATH" =~ [[:cntrl:]] ]]; then
    echo "error: INSTALL_DIR contains unsafe control characters" >&2
    exit 1
fi
DESKTOP_EXEC="${UI_BIN_PATH//\\/\\\\}"
DESKTOP_EXEC="${DESKTOP_EXEC//\"/\\\"}"
DESKTOP_EXEC="${DESKTOP_EXEC//\`/\\\`}"
DESKTOP_EXEC="${DESKTOP_EXEC//\$/\\\$}"
DESKTOP_EXEC="${DESKTOP_EXEC//%/%%}"

cat > "$STAGE_DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Pomodoro Timer
GenericName=Pomodoro Focus Timer
Comment=Control and configure the XFCE Pomodoro panel timer
Exec="$DESKTOP_EXEC"
Icon=appointment-soon
Terminal=false
Categories=Utility;GTK;
StartupNotify=true
EOF
chmod 0644 "$STAGE_DESKTOP"
mv -f -- "$STAGE_DESKTOP" "$DESKTOP_PATH"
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
echo "Installed CLI:     $BIN_PATH"
echo "Installed GUI:     $UI_BIN_PATH"
echo "Installed Desktop: $DESKTOP_PATH"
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
  5. Open the GUI anytime from Applications -> Accessories -> Pomodoro Timer.
EOF
fi
