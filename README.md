<p align="center">
  <img src="docs/banner.png" alt="pomodoro-xfce — XFCE Panel Pomodoro Timer written in Blood" width="100%">
</p>

# pomodoro-xfce

A lightweight, security-hardened native **XFCE Panel** Pomodoro timer widget, written in [Blood](https://blood-lang.org).

## 1. Install (Debian / Ubuntu / Mint XFCE)

### Option A: `.deb` Package *(Recommended — no Blood or Clang needed)*

Download `xfce4-pomodoro-plugin_<version>-1_amd64.deb` and `SHA256SUMS.txt` from [GitHub Releases](https://github.com/mehdignu/pomodoro-xfce/releases/latest), verify the checksum, and install:

```bash
sha256sum --ignore-missing -c SHA256SUMS.txt
sudo apt install ./xfce4-pomodoro-plugin_*_amd64.deb
```

### Option B: Build from Source

```bash
# Install Clang 16+ (required by Blood), XFCE panel headers, notifications, and GTK3 bindings
sudo apt install clang lld libxfce4panel-2.0-dev libxfce4ui-2-dev pkg-config libnotify-bin python3-gi gir1.2-gtk-3.0

# Install Blood (verifies SHA-256 checksums)
curl -fsSL https://blood-lang.org/install.sh | sh
export PATH="$HOME/.blood/bin:$PATH"

# Clone, test, and install CLI + GTK3 GUI + native XFCE panel plugin
git clone https://github.com/mehdignu/pomodoro-xfce.git
cd pomodoro-xfce
./scripts/install-xfce.sh
```

*(Prefer building your own `.deb` locally? Run `./scripts/build-deb.sh`. Prefer GenMon without root? Pass `--no-panel-plugin` and use `xfce4-genmon-plugin` with `~/.local/bin/pomodoro-xfce render`.)*

## 2. Add to Your XFCE Panel

1. Right-click your XFCE panel → **Panel** → **Add New Items…**
2. Select **Pomodoro Timer** and click **Add**.

That's it—no manual command or polling configuration required.

## 3. How to Use

- **Left-click** the timer on the panel to **Start**, **Pause**, or **Resume** immediately.
- **Right-click** the timer on the panel for the native menu:
  - **Start / Pause / Resume**
  - **Open GUI** (opens the GTK3 control & settings window)
  - **Reset** / **Reset Cycle**
  - **Skip Phase**
  - **Exit (Remove from Panel)**
- **GUI window:** Also available under **Applications → Accessories → Pomodoro Timer** (or `~/.local/bin/pomodoro-xfce-ui`) with live progress bar, keyboard shortcuts (`Space`, `R`, `S`, `Esc`), and collapsible Settings.
- **Panel icons:** `🍅` Focus · `☕` Short break · `🌿` Long break · `⏸` Paused · `· N` Completed today.
- **Alerts:** Sends a desktop notification and plays a sound chime when an interval finishes.

### CLI Commands & Keyboard Shortcuts

| Command | Action |
| --- | --- |
| `pomodoro-xfce toggle` | Start/resume if stopped, pause if running |
| `pomodoro-xfce start` / `pause` | Explicitly start or pause |
| `pomodoro-xfce reset [--all]` | Reset current phase (`--all` also resets cycle) |
| `pomodoro-xfce skip` | Jump to the next phase (work ↔ break) |
| `pomodoro-xfce status [--json]` | Print current status (or JSON snapshot) |
| `pomodoro-xfce config` | Show active JSON config (`config path` prints path) |

You can bind any command (or `~/.local/bin/pomodoro-xfce-ui`) in **XFCE Settings → Keyboard → Application Shortcuts**.

## 4. Configure

Edit via the GUI **Settings** expander, `~/.config/pomodoro-xfce/config.json`, or CLI:

```bash
pomodoro-xfce config set work 50                # Focus minutes (default: 25)
pomodoro-xfce config set short-break 10         # Short break minutes (default: 5)
pomodoro-xfce config set long-break 20          # Long break minutes (default: 15)
pomodoro-xfce config set interval 4             # Focus sessions before long break
pomodoro-xfce config set auto-start-breaks true # Auto-start breaks (default: false)
pomodoro-xfce config set auto-start-work false  # Auto-start focus (default: false)
pomodoro-xfce config set notifications true     # Desktop notifications (default: true)
pomodoro-xfce config set sound false            # Sound chime (default: true)
pomodoro-xfce config set show-count true        # Show daily count in panel (default: true)
```

Files (XDG-compliant, overridable via `POMODORO_XFCE_CONFIG` and `POMODORO_XFCE_STATE`):
- **Config:** `~/.config/pomodoro-xfce/config.json`
- **State:** `~/.local/state/pomodoro-xfce/state.json`

## 5. Uninstall

Right-click **Pomodoro Timer** on the panel → **Exit (Remove from Panel)**, then:

- **If installed via `.deb`:**
  ```bash
  sudo apt remove xfce4-pomodoro-plugin
  ```
  *(Optionally remove `~/.config/pomodoro-xfce` and `~/.local/state/pomodoro-xfce` if you also want to delete your config/state.)*
- **If installed from source:**
  ```bash
  ./scripts/uninstall-xfce.sh
  ```
  *(Removes the CLI, GTK3 GUI, desktop entry, panel plugin, and config/state files cleanly; pass `--dry-run` to preview or `--keep-config` to keep `config.json`.)*

## Security & Testing

- **Minimal surface:** Blood core has zero network access, zero FFI/unsafe code, and zero third-party deps (`caps: [.Clock, .Env, .Fs, .Process, .Stdio]`).
- **Hardened execution:** Zero shell calls anywhere; native panel plugin compiles with `-Wall -Wextra -Werror -fstack-protector-strong -D_FORTIFY_SOURCE=2 -Wl,-z,relro,-z,now` and runs isolated (`X-XFCE-Internal=false`). Config/state reads refuse symlinks/FIFOs (64 KiB cap) and write atomically (`0600` in `0700` dirs).

```bash
blood check && blood lint && blood test
python3 -m unittest discover -s ui -p 'test_*.py'
```

## License

MIT — see [LICENSE](LICENSE).
