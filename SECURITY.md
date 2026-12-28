# Security Policy

## Reporting a Vulnerability

Please report suspected security vulnerabilities privately through GitHub's **Security** tab (**Report a vulnerability** / Private Vulnerability Reporting) rather than opening a public issue.

## Security Design

`pomodoro-xfce` is built to keep its local desktop attack surface minimal:

- **Capability boundary:** `package.blood` restricts host access to `[.Clock, .Env, .Fs, .Process, .Stdio]` with zero third-party dependencies, zero network access, and zero FFI/`Unsafe` code.
- **No shell execution:** External helpers (`notify-send`, `paplay`, `aplay`, `xfce4-panel`) are spawned directly via `posix_spawn`—never through `sh -c`—preferring absolute `/usr/bin/*` paths with `--` option terminators.
- **Input & state hardening:** GenMon plugin IDs, hex colors, sound paths, and `<txtclick>` paths are strictly validated against injection and tag breakout; tampered state timestamps/counters use saturating/overflow-safe bounds.
- **Safe file I/O:** Config and state JSON files are read via `O_NOFOLLOW | O_NONBLOCK` with a 64 KiB cap (blocking symlink, FIFO, and OOM attacks) and written atomically with owner-only (`0600`) file permissions inside `0700` directories.
- **Hardened native XFCE4 panel plugin:** `panel-plugin/pomodoro-panel.c` runs as an isolated external plugin (`X-XFCE-Internal=false`), compiles with `-Wall -Wextra -Werror -fstack-protector-strong -D_FORTIFY_SOURCE=2` and Full RELRO (`-Wl,-z,relro,-z,now`), uses zero shell calls and no `$PATH`-searching spawns, verifies binary ownership/non-world-writable directories, and validates Pango markup before rendering.
- **Hardened GTK3 GUI:** `ui/pomodoro-xfce-ui` uses only Python stdlib + system GTK3 (`python3-gi`), never invokes a shell (`shell=False`), verifies the backend binary is non-world-writable, validates CSS hex colors strictly, makes zero network calls, and delegates all state/config writes to the Blood binary.
- **Safe installation/uninstallation:** Both `scripts/install-xfce.sh` and `scripts/uninstall-xfce.sh` refuse symlinks, stage binary installs atomically, and avoid `rm -rf`.
