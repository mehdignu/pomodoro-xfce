#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/dist}"
DEB_REVISION="${DEB_REVISION:-1}"

usage() {
    cat <<'EOF'
Usage: ./scripts/build-deb.sh [options]

Builds a Debian/Ubuntu XFCE panel plugin package:
  dist/xfce4-pomodoro-plugin_<version>-<rev>_<arch>.deb

Options:
  --out-dir DIR   Output directory (default: ./dist)
  -h, --help      Show this help
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --out-dir)
            if [ "$#" -lt 2 ]; then
                echo "error: --out-dir requires a directory argument" >&2
                exit 2
            fi
            OUT_DIR="$2"
            shift
            ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "error: unknown option '$1' (run with --help)" >&2
            exit 2
            ;;
    esac
    shift
done

# Locate Blood compiler
if command -v blood >/dev/null 2>&1; then
    BLOOD_BIN="$(command -v blood)"
elif [ -x "$HOME/.blood/bin/blood" ]; then
    BLOOD_BIN="$HOME/.blood/bin/blood"
else
    echo "error: Blood compiler not found." >&2
    exit 1
fi

for tool in dpkg dpkg-deb pkg-config md5sum; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "error: required packaging tool '$tool' not found." >&2
        exit 1
    fi
done

if ! pkg-config --exists libxfce4panel-2.0 gtk+-3.0; then
    echo "error: XFCE4 panel dev headers not found." >&2
    echo "Install them with: sudo apt install libxfce4panel-2.0-dev libxfce4ui-2-dev pkg-config" >&2
    exit 1
fi

VERSION="$(sed -nE 's/^[[:space:]]*version:[[:space:]]*"([0-9]+\.[0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' "$REPO_ROOT/package.blood" | head -n 1)"
if [ -z "$VERSION" ]; then
    echo "error: could not parse SemVer version from package.blood" >&2
    exit 1
fi

ARCH="$(dpkg --print-architecture)"
XFCE_LIBDIR="$(pkg-config --variable=libdir libxfce4panel-2.0)"
# Strip leading slash for staging under pkg root
REL_LIBDIR="${XFCE_LIBDIR#/}"

PKG_NAME="xfce4-pomodoro-plugin"
DEB_FILE="${PKG_NAME}_${VERSION}-${DEB_REVISION}_${ARCH}.deb"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT
PKG_ROOT="$WORK_DIR/pkg"

install -d -m 0755 \
    "$PKG_ROOT/DEBIAN" \
    "$PKG_ROOT/usr/bin" \
    "$PKG_ROOT/${REL_LIBDIR}/xfce4/panel/plugins" \
    "$PKG_ROOT/usr/share/xfce4/panel/plugins" \
    "$PKG_ROOT/usr/share/applications" \
    "$PKG_ROOT/usr/share/doc/${PKG_NAME}"

echo "==> Building portable Blood release binary (BLOOD_CPU=generic)..."
(
    cd "$REPO_ROOT"
    BLOOD_CPU=generic "$BLOOD_BIN" build --release -o "$PKG_ROOT/usr/bin/pomodoro-xfce"
)
chmod 0755 "$PKG_ROOT/usr/bin/pomodoro-xfce"

echo "==> Installing GTK3 GUI companion..."
install -m 0755 "$REPO_ROOT/ui/pomodoro-xfce-ui" "$PKG_ROOT/usr/bin/pomodoro-xfce-ui"

echo "==> Building hardened native XFCE4 panel plugin..."
# shellcheck disable=SC2046
"${BLOOD_CC:-clang}" -std=c11 -fPIC -O2 -Wall -Wextra -Werror -Wformat=2 -Wshadow \
    -fstack-protector-strong -D_FORTIFY_SOURCE=2 \
    $(pkg-config --cflags libxfce4panel-2.0 gtk+-3.0) \
    -o "$PKG_ROOT/${REL_LIBDIR}/xfce4/panel/plugins/libpomodoro-xfce.so" \
    "$REPO_ROOT/panel-plugin/pomodoro-panel.c" \
    -shared -Wl,--as-needed -Wl,-z,relro,-z,now \
    $(pkg-config --libs libxfce4panel-2.0 gtk+-3.0)
chmod 0644 "$PKG_ROOT/${REL_LIBDIR}/xfce4/panel/plugins/libpomodoro-xfce.so"

install -m 0644 "$REPO_ROOT/panel-plugin/pomodoro-xfce.desktop" \
    "$PKG_ROOT/usr/share/xfce4/panel/plugins/pomodoro-xfce.desktop"

cat > "$PKG_ROOT/usr/share/applications/pomodoro-xfce.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Version=1.0
Name=Pomodoro Timer
GenericName=Pomodoro Focus Timer
Comment=Control and configure the XFCE Pomodoro panel timer
Exec="/usr/bin/pomodoro-xfce-ui"
Icon=appointment-soon
Terminal=false
Categories=Utility;GTK;
StartupNotify=true
EOF
chmod 0644 "$PKG_ROOT/usr/share/applications/pomodoro-xfce.desktop"

install -m 0644 "$REPO_ROOT/README.md" "$PKG_ROOT/usr/share/doc/${PKG_NAME}/README.md"
cat > "$PKG_ROOT/usr/share/doc/${PKG_NAME}/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: pomodoro-xfce
Source: https://github.com/mehdignu/pomodoro-xfce

Files: *
Copyright: 2026 mehdignu
License: MIT
$(sed 's/^$/./; s/^/ /' "$REPO_ROOT/LICENSE")
EOF
chmod 0644 "$PKG_ROOT/usr/share/doc/${PKG_NAME}/copyright"

# Compute Installed-Size (KiB) and standard DEBIAN/md5sums
INSTALLED_SIZE="$(du -sk "$PKG_ROOT/usr" | awk '{print $1}')"
(
    cd "$PKG_ROOT"
    find usr -type f -print0 | LC_ALL=C sort -z | xargs -0 md5sum > DEBIAN/md5sums
)
chmod 0644 "$PKG_ROOT/DEBIAN/md5sums"

cat > "$PKG_ROOT/DEBIAN/control" <<EOF
Package: ${PKG_NAME}
Version: ${VERSION}-${DEB_REVISION}
Section: xfce
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Depends: xfce4-panel (>= 4.16), libxfce4panel-2.0-4 (>= 4.16), libgtk-3-0t64 | libgtk-3-0, libglib2.0-0t64 | libglib2.0-0, libc6 (>= 2.34), python3, python3-gi, gir1.2-gtk-3.0
Recommends: libnotify-bin, pulseaudio-utils | alsa-utils, sound-theme-freedesktop
Maintainer: mehdignu <5521531+mehdignu@users.noreply.github.com>
Homepage: https://github.com/mehdignu/pomodoro-xfce
Description: Native Pomodoro timer plugin for the XFCE panel
 A lightweight, security-hardened Pomodoro timer for the XFCE4 panel
 whose core timer engine is written in Blood.
 .
 Includes the native XFCE4 panel plugin (selectable in Panel -> Add New Items
 with a right-click context menu for Start/Pause, Open GUI, Reset, Skip,
 and Exit), a GTK3 companion control/settings window, and full CLI controls
 for XFCE keyboard shortcuts.
EOF
chmod 0644 "$PKG_ROOT/DEBIAN/control"

mkdir -p "$OUT_DIR"
DEST_DEB="$OUT_DIR/$DEB_FILE"
if [ -L "$DEST_DEB" ]; then
    echo "error: refusing to overwrite symlink at $DEST_DEB" >&2
    exit 1
fi

echo "==> Packing $DEST_DEB (root:root ownership)..."
dpkg-deb --root-owner-group --build "$PKG_ROOT" "$DEST_DEB"

echo ""
dpkg-deb -I "$DEST_DEB"
echo ""
dpkg-deb -c "$DEST_DEB"
echo ""
echo "Built Debian package: $DEST_DEB"
