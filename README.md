<p align="center">
  <img src="docs/banner.png" alt="pomodoro-xfce — XFCE Panel Pomodoro Timer built with Blood" width="100%">
</p>

# pomodoro-xfce

A lightweight, security-hardened Pomodoro timer widget for the **XFCE Panel** (`xfce4-genmon-plugin`), written in [Blood](https://blood-lang.org).

## 1. Install (Debian / XFCE)

```bash
# Install Clang 16+ (required by Blood), XFCE Generic Monitor, notifications, and GTK3 bindings
sudo apt install clang lld xfce4-genmon-plugin libnotify-bin python3-gi gir1.2-gtk-3.0

# Install Blood (verifies SHA-256 checksums)
curl -fsSL https://blood-lang.org/install.sh | sh
export PATH="$HOME/.blood/bin:$PATH"

# Clone, test, and install CLI + GTK3 GUI + Applications menu entry
git clone https://github.com/mehdignu/pomodoro-xfce.git
cd pomodoro-xfce
./scripts/install-xfce.sh
```

## 2. Add to Your XFCE Panel

1. Right-click your XFCE panel → **Panel** → **Add New Items…** → add **Generic Monitor**.
2. Right-click the new widget → **Properties**:
   - **Command:** `/home/<your-user>/.local/bin/pomodoro-xfce render`
   - **Label:** unchecked
   - **Period (s):** `1.00`
3. *(Optional)* Run `./scripts/install-xfce.sh` once more so clicks and shortcuts refresh the panel immediately instead of waiting up to 1 second.

## 3. How to Use

- **Panel click:** Left-click the panel timer to start, pause, or resume.
- **GUI window:** Open **Applications → Accessories → Pomodoro Timer** (or run `~/.local/bin/pomodoro-xfce-ui`) for full visual controls, a progress bar, and an expandable Settings panel (`Space` start/pause, `R` reset, `S` skip, `Esc` close).
  - Want clicking the panel timer to open the GUI instead? Toggle **Open GUI on panel click** inside Settings (or run `pomodoro-xfce config set click-action gui`).
- **Hover** over the panel widget to see phase, remaining time, daily count, and cycle progress.
- **Panel icons:** `🍅` Focus · `☕` Short break · `🌿` Long break · `⏸` Paused · `· N` Completed today.
- **Alerts:** Sends a desktop notification and plays a sound chime when an interval finishes.

### CLI Commands

| Command | Action |
| --- | --- |
| `pomodoro-xfce toggle` | Start/resume if stopped, pause if running |
| `pomodoro-xfce start` / `pause` | Explicitly start or pause |
| `pomodoro-xfce reset [--all]` | Reset current phase (`--all` also resets cycle) |
| `pomodoro-xfce skip` | Jump to the next phase (work ↔ break) |
| `pomodoro-xfce status [--json]` | Print current status (or JSON snapshot) |
| `pomodoro-xfce config` | Show active JSON config (`config path` prints path) |

### Keyboard Shortcuts (Optional)

In **XFCE Settings → Keyboard → Application Shortcuts**, bind:
- `/home/<your-user>/.local/bin/pomodoro-xfce toggle` — Start / Pause
- `/home/<your-user>/.local/bin/pomodoro-xfce-ui` — Open Pomodoro GUI
- `/home/<your-user>/.local/bin/pomodoro-xfce reset` — Reset
- `/home/<your-user>/.local/bin/pomodoro-xfce skip` — Skip phase

## 4. Configure

Update settings via CLI or edit `~/.config/pomodoro-xfce/config.json` directly:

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

Remove the panel widget (right-click it → **Remove**) and run:

```bash
./scripts/uninstall-xfce.sh
```

This removes `~/.local/bin/pomodoro-xfce`, `~/.local/bin/pomodoro-xfce-ui`, the desktop menu entry, and the config/state files and directories cleanly (pass `--dry-run` to preview or `--keep-config` to keep `config.json`). If you added XFCE keyboard shortcuts, remove them in **Settings → Keyboard → Application Shortcuts**.

## Security & Testing

- **Minimal surface:** Zero network access, zero FFI/unsafe code, zero third-party packages (`caps: [.Clock, .Env, .Fs, .Process, .Stdio]`).
- **Hardened execution:** No shell (`sh -c`) calls; system helpers are invoked directly with `--` terminators and validated inputs. Config/state reads refuse symlinks/FIFOs (64 KiB cap) and write atomically with `0600` permissions.

```bash
blood check && blood lint
blood test                                           # Full suite (requires Clang 16+)
blood test --engine vm --skip-tag native             # Pure + property tests without Clang
```

## License

MIT — see [LICENSE](LICENSE).
