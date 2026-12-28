#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
KEEP_CONFIG=0

usage() {
    cat <<'EOF'
Usage: ./scripts/uninstall-xfce.sh [options]

Cleanly removes the installed pomodoro-xfce binary, state, and configuration files.

Options:
  --keep-config  Keep config.json (only remove binary and state files)
  --dry-run      Show what would be removed without deleting anything
  -h, --help     Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --keep-config) KEEP_CONFIG=1 ;;
        --dry-run) DRY_RUN=1 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "error: unknown option '$1' (run with --help)" >&2
            exit 2
            ;;
    esac
    shift
done

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
BIN_PATH="$INSTALL_DIR/pomodoro-xfce"
UI_BIN_PATH="$INSTALL_DIR/pomodoro-xfce-ui"
DESKTOP_PATH="${XDG_DATA_HOME:-$HOME/.local/share}/applications/pomodoro-xfce.desktop"

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/pomodoro-xfce"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pomodoro-xfce"
CONFIG_FILE="${POMODORO_XFCE_CONFIG:-$CONFIG_DIR/config.json}"
STATE_FILE="${POMODORO_XFCE_STATE:-$STATE_DIR/state.json}"

REMOVED_ANY=0

safe_rm_file() {
    local target="$1"
    if [ -z "$target" ] || [ "$target" = "/" ] || [ "$target" = "$HOME" ]; then
        echo "skip: refusing unsafe path '$target'" >&2
        return
    fi
    if [ -L "$target" ]; then
        echo "skip: refusing to remove symlink $target (remove manually if intended)" >&2
        return
    fi
    if [ -f "$target" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            echo "[dry-run] would remove file: $target"
        else
            rm -f -- "$target"
            echo "removed file: $target"
        fi
        REMOVED_ANY=1
    fi
}

safe_rmdir_empty() {
    local dir="$1"
    if [ -z "$dir" ] || [ "$dir" = "/" ] || [ "$dir" = "$HOME" ]; then
        return
    fi
    if [ "$(basename "$dir")" != "pomodoro-xfce" ]; then
        return
    fi
    if [ -L "$dir" ] || [ ! -d "$dir" ]; then
        return
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        if [ -z "$(find "$dir" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
            echo "[dry-run] would remove empty dir: $dir"
        else
            echo "[dry-run] dir would be removed if empty: $dir"
        fi
        return
    fi
    if rmdir -- "$dir" 2>/dev/null; then
        echo "removed dir:  $dir"
        REMOVED_ANY=1
    else
        echo "kept non-empty dir: $dir (remove manually if unneeded)"
    fi
}

# 1. Remove installed binaries and desktop menu entry
safe_rm_file "$BIN_PATH"
safe_rm_file "$UI_BIN_PATH"
safe_rm_file "$DESKTOP_PATH"

# 2. Remove state file & empty state directory
safe_rm_file "$STATE_FILE"
safe_rmdir_empty "$STATE_DIR"

# 3. Remove config file & empty config directory (unless --keep-config)
if [ "$KEEP_CONFIG" -eq 0 ]; then
    safe_rm_file "$CONFIG_FILE"
    safe_rmdir_empty "$CONFIG_DIR"
else
    echo "kept config (--keep-config): $CONFIG_FILE"
fi

# 4. Remove native XFCE4 panel plugin system files if installed
safe_rm_root_file() {
    local target="$1"
    if [ -L "$target" ]; then
        echo "skip: refusing to remove symlink $target (remove manually if intended)" >&2
        return
    fi
    if [ -f "$target" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            echo "[dry-run] would remove system plugin file: $target"
        elif [ -w "$(dirname -- "$target")" ]; then
            rm -f -- "$target"
            echo "removed file: $target"
        else
            sudo rm -f -- "$target"
            echo "removed system file: $target"
        fi
        REMOVED_ANY=1
    fi
}

PANEL_PLUGIN_FILES=(
    "/usr/share/xfce4/panel/plugins/pomodoro-xfce.desktop"
)
for so_cand in /usr/lib/*/xfce4/panel/plugins/libpomodoro-xfce.so /usr/lib/xfce4/panel/plugins/libpomodoro-xfce.so; do
    if [ -f "$so_cand" ] || [ -L "$so_cand" ]; then
        PANEL_PLUGIN_FILES+=("$so_cand")
    fi
done
for sys_file in "${PANEL_PLUGIN_FILES[@]}"; do
    safe_rm_root_file "$sys_file"
done

# 5. Check for active XFCE Generic Monitor panel items still pointing at pomodoro-xfce
PANEL_DIR="$HOME/.config/xfce4/panel"
FOUND_GENMON=()
if [ -d "$PANEL_DIR" ]; then
    for rc in "$PANEL_DIR"/genmon-*.rc; do
        if [ ! -f "$rc" ] || [ -L "$rc" ]; then
            continue
        fi
        if grep -Fq -- "pomodoro-xfce" "$rc" 2>/dev/null; then
            FOUND_GENMON+=("$(basename -- "$rc" .rc)")
        fi
    done
fi

echo ""
if [ "$DRY_RUN" -eq 1 ]; then
    echo "Dry run complete (no files were deleted)."
elif [ "$REMOVED_ANY" -eq 1 ]; then
    echo "pomodoro-xfce uninstalled cleanly."
else
    echo "Nothing to remove (pomodoro-xfce was not installed in default locations)."
fi

if [ "${#FOUND_GENMON[@]}" -gt 0 ]; then
    echo ""
    echo "Finish removing from XFCE:"
    echo "  - Panel widget (${FOUND_GENMON[*]}): right-click the widget on your panel -> Remove"
    echo "  - Keyboard shortcuts (if added): Settings -> Keyboard -> Application Shortcuts"
else
    echo ""
    echo "If you added the Generic Monitor widget or keyboard shortcuts in XFCE, remove them via:"
    echo "  - Panel: right-click widget -> Remove"
    echo "  - Shortcuts: Settings -> Keyboard -> Application Shortcuts"
fi
