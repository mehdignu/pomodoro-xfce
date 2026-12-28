#!/usr/bin/env bash
set -euo pipefail

INSTALL_PANEL_PLUGIN=1

usage() {
    cat <<'EOF'
Usage: ./scripts/install-xfce.sh [options]

Builds and installs the pomodoro-xfce Blood CLI, GTK3 GUI, Applications menu entry,
and (when libxfce4panel-2.0-dev is installed) the native XFCE4 panel plugin.

Options:
  --no-panel-plugin  Skip building/installing the native XFCE4 panel plugin (.so)
  -h, --help         Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --no-panel-plugin) INSTALL_PANEL_PLUGIN=0 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "error: unknown option '$1' (run with --help)" >&2
            exit 2
            ;;
    esac
    shift
done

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
STAGE_SO=""
trap 'rm -f -- "$STAGE_BIN" "$STAGE_UI" "$STAGE_DESKTOP" "${STAGE_SO:-}"' EXIT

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

# Build & install native XFCE4 panel plugin (selectable directly in Panel -> Add New Items...)
PANEL_PLUGIN_INSTALLED=0
PANEL_SO_DEST=""
PANEL_DESKTOP_DEST=""
if [ "$INSTALL_PANEL_PLUGIN" -eq 1 ]; then
    if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists libxfce4panel-2.0 gtk+-3.0; then
        XFCE_LIBDIR="$(pkg-config --variable=libdir libxfce4panel-2.0)"
        PANEL_LIB_DIR="${XFCE_LIBDIR}/xfce4/panel/plugins"
        PANEL_DATA_DIR="/usr/share/xfce4/panel/plugins"
        PANEL_SO_DEST="${PANEL_LIB_DIR}/libpomodoro-xfce.so"
        PANEL_DESKTOP_DEST="${PANEL_DATA_DIR}/pomodoro-xfce.desktop"

        for dst in "$PANEL_SO_DEST" "$PANEL_DESKTOP_DEST"; do
            if [ -L "$dst" ]; then
                echo "error: refusing to overwrite symlink at $dst" >&2
                exit 1
            fi
        done

        echo "==> Building native XFCE4 panel plugin..."
        STAGE_SO="$(mktemp "${TMPDIR:-/tmp}/libpomodoro-xfce.XXXXXX.so")"
        # shellcheck disable=SC2046
        "${BLOOD_CC:-clang}" -std=c11 -fPIC -O2 -Wall -Wextra -Werror -Wformat=2 -Wshadow \
            -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
            $(pkg-config --cflags libxfce4panel-2.0 gtk+-3.0) \
            -o "$STAGE_SO" "$REPO_ROOT/panel-plugin/pomodoro-panel.c" \
            -shared -Wl,-z,relro,-z,now \
            $(pkg-config --libs libxfce4panel-2.0 gtk+-3.0)

        echo "==> Installing native XFCE4 panel plugin (requires root for /usr)..."
        if [ "$(id -u)" -eq 0 ]; then
            install -d -m 0755 "$PANEL_LIB_DIR" "$PANEL_DATA_DIR"
            install -m 0755 "$STAGE_SO" "$PANEL_SO_DEST"
            install -m 0644 "$REPO_ROOT/panel-plugin/pomodoro-xfce.desktop" "$PANEL_DESKTOP_DEST"
        else
            sudo install -d -m 0755 "$PANEL_LIB_DIR" "$PANEL_DATA_DIR"
            sudo install -m 0755 "$STAGE_SO" "$PANEL_SO_DEST"
            sudo install -m 0644 "$REPO_ROOT/panel-plugin/pomodoro-xfce.desktop" "$PANEL_DESKTOP_DEST"
        fi
        rm -f -- "$STAGE_SO"
        STAGE_SO=""
        PANEL_PLUGIN_INSTALLED=1
    else
        echo "note: skipping native XFCE4 panel plugin (install headers with: sudo apt install libxfce4panel-2.0-dev libxfce4ui-2-dev pkg-config)"
    fi
fi

trap - EXIT

# Keep newly created config directories/files owner-only.
(umask 077 && "$BIN_PATH" config init)

# Auto-detect an existing legacy GenMon plugin if present.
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
fi

echo ""
echo "Installed CLI:     $BIN_PATH"
echo "Installed GUI:     $UI_BIN_PATH"
echo "Installed Desktop: $DESKTOP_PATH"
if [ "$PANEL_PLUGIN_INSTALLED" -eq 1 ]; then
    echo "Installed Plugin:  $PANEL_SO_DEST"
    echo "Installed Entry:   $PANEL_DESKTOP_DEST"
fi
"$BIN_PATH" version

if [ "$PANEL_PLUGIN_INSTALLED" -eq 1 ]; then
    cat <<'EOF'

Add the widget to your XFCE panel:
  1. Right-click your XFCE panel -> Panel -> Add New Items...
  2. Select "Pomodoro Timer" and click Add.
  3. Left-click to Start/Pause; right-click for Start/Pause, Open GUI, Reset, Skip, or Exit.
EOF
elif [ -z "$DETECTED_GENMON" ]; then
    cat <<EOF

To enable the native "Pomodoro Timer" panel item, install the XFCE dev headers and re-run:
  sudo apt install libxfce4panel-2.0-dev libxfce4ui-2-dev pkg-config
  ./scripts/install-xfce.sh

Or use Generic Monitor (xfce4-genmon-plugin) manually with:
  Command:    $BIN_PATH render
  Label:      (unchecked)
  Period (s): 1.00
EOF
fi
