# pomodoro-xfce

A fast, zero-dependency Pomodoro timer widget for the **XFCE Panel** (`xfce4-genmon-plugin`) on Debian/Linux, written in [Blood](https://blood-lang.org).

## Features

- **Native XFCE Panel Widget** via `xfce4-genmon-plugin` (Generic Monitor) with Pango color-coded states, pause indicator, daily completed badge, and rich hover tooltip.
- **Click to Start / Pause** directly on the panel timer (`<txtclick>`), with optional 0ms instant refresh via `xfce4-panel --plugin-event`.
- **Zero-Write 1-Second Polling**: stores wall-clock target timestamps (`ends_at_epoch_s`) instead of ticking a counter on disk every second, so countdowns stay drift-free across system sleep and only write atomically on state changes.
- **Full CLI Controls** (`toggle`, `start`, `pause`, `reset`, `skip`, `status`, `config`) ready to bind to XFCE Keyboard Shortcuts.
- **Configurable Durations & Local Daily Counter**: customizable work, short break, long break, and cycle interval with automatic midnight rollover in your local timezone.
- **Desktop Notifications & Sound Chime**: triggers `notify-send` (`xfce4-notifyd`) and optional non-blocking audio chimes (`paplay` / `aplay`) when intervals finish.
- **Built with Blood's Effect System**: explicit package capabilities (`caps: [.Clock, .Env, .Fs, .Process, .Stdio]`), atomic file writes, property-based state machine tests, and deterministic effect-injected tests.

## Prerequisites (Debian / XFCE)

```bash
# 1. Install Clang 16+ (required by Blood for native builds) and XFCE GenMon / notifications
sudo apt install clang lld xfce4-genmon-plugin libnotify-bin

# 2. Install the Blood toolchain
curl -fsSL https://blood-lang.org/install.sh | sh
export PATH="$HOME/.blood/bin:$PATH"
```

## Build & Install

```bash
git clone https://github.com/mehdignu/pomodoro-xfce.git
cd pomodoro-xfce
./scripts/install-xfce.sh
```

Or build manually with Blood:

```bash
blood build --release -o ~/.local/bin/pomodoro-xfce
~/.local/bin/pomodoro-xfce config init
```

## Add to XFCE Panel (Generic Monitor)

1. Right-click your XFCE panel → **Panel** → **Add New Items…**
2. Select **Generic Monitor** and click **Add**.
3. Right-click the new widget → **Properties**:
   - **Command:** `/home/<your-user>/.local/bin/pomodoro-xfce render`
   - **Label:** unchecked
   - **Period (s):** `1.00`
4. *(Optional)* Re-run `./scripts/install-xfce.sh` (or set `genmon_id` in `config.json`, e.g., `pomodoro-xfce config set genmon-id genmon-21`) so clicks and keyboard shortcuts refresh the panel instantaneously instead of waiting up to 1 second.

## Recommended XFCE Keyboard Shortcuts

In **Settings → Keyboard → Application Shortcuts**, you can bind commands such as:

| Action | Command |
| --- | --- |
| Start / Pause | `/home/<your-user>/.local/bin/pomodoro-xfce toggle` |
| Reset current phase | `/home/<your-user>/.local/bin/pomodoro-xfce reset` |
| Skip to next phase | `/home/<your-user>/.local/bin/pomodoro-xfce skip` |

## CLI Reference

```text
pomodoro-xfce [render] [--bin PATH]   Output XFCE GenMon XML (default)
pomodoro-xfce toggle                  Start/resume if stopped, pause if running
pomodoro-xfce start                   Start or resume the current interval
pomodoro-xfce pause                   Pause a running interval
pomodoro-xfce reset [--all]           Reset current phase (--all resets cycle)
pomodoro-xfce skip                    Skip to next phase (work <-> break)
pomodoro-xfce status                  Print human-readable timer status
pomodoro-xfce config                  Print effective JSON configuration
pomodoro-xfce config init             Write default config.json if absent
pomodoro-xfce config path             Print config.json path
pomodoro-xfce config set KEY VALUE    Update a config option and save
```

Examples:

```bash
pomodoro-xfce config set work 50
pomodoro-xfce config set short-break 10
pomodoro-xfce config set long-break 20
pomodoro-xfce config set auto-start-breaks true
pomodoro-xfce config set sound false
```

## Configuration & State Files

Paths follow the XDG Base Directory Specification (overridable via `POMODORO_XFCE_CONFIG` and `POMODORO_XFCE_STATE`):

- **Config:** `~/.config/pomodoro-xfce/config.json`
- **State:** `~/.local/state/pomodoro-xfce/state.json`

Default `config.json`:

```json
{
  "work_minutes": 25,
  "short_break_minutes": 5,
  "long_break_minutes": 15,
  "long_break_interval": 4,
  "auto_start_breaks": false,
  "auto_start_work": false,
  "notifications": true,
  "sound_enabled": true,
  "work_done_sound": "/usr/share/sounds/freedesktop/stereo/complete.oga",
  "break_done_sound": "/usr/share/sounds/freedesktop/stereo/bell.oga",
  "genmon_id": "",
  "show_daily_count": true,
  "color_work": "#FF6B6B",
  "color_short_break": "#4ECDC4",
  "color_long_break": "#74B9FF",
  "color_paused": "#FDCB6E",
  "color_idle": "#B2BEC3"
}
```

## Security

- **Zero network / zero FFI / zero third-party deps:** `package.blood` restricts host capabilities to `[.Clock, .Env, .Fs, .Process, .Stdio]` with no external packages or `unsafe` FFI.
- **No shell invocation (`sh -c` is never used):** desktop notifications (`notify-send`), detached audio playback (`paplay`/`aplay`), and panel refreshes (`xfce4-panel`) are spawned directly via `posix_spawn`, preferring absolute `/usr/bin/*` paths with `--` option terminators to resist `$PATH` hijacking and flag injection.
- **Strict input validation:** GenMon plugin IDs (`[A-Za-z0-9_-]{1,64}`), Pango hex colors (`#RGB`/`#RRGGBB`/`#RRGGBBAA`), audio file paths (absolute, no `..`, no control bytes), and `<txtclick>` binary paths (no `<`, `>`, or control bytes) are validated against injection and tag breakout.
- **Safe file I/O:** `config.json` and `state.json` are read via `read_regular_bounded_nofollow` (`O_NOFOLLOW | O_NONBLOCK`, 64 KiB cap — resisting symlink, FIFO, and OOM attacks) and written atomically with owner-only (`0600`) permissions.

## Development & Testing

```bash
blood check                              # Type, ownership, effect, and capability check
blood lint                               # Static lint checks
blood test                               # Full native + VM test suite (requires Clang 16+)
blood test --engine vm --skip-tag native --seeds 0:100  # Pure + property tests in Blood VM (no Clang needed)
```

## License

MIT — see [LICENSE](LICENSE).
