# nolo-apps

**A keyboard-driven macOS terminal manager for installing, resetting, removing, and auditing Antigravity IDE and CLI.**

Zero dependencies. One Bash file. Live status, dry-run mode, confirmed deletes, and scriptable flags.

![platform](https://img.shields.io/badge/platform-macOS-lightgrey)
![shell](https://img.shields.io/badge/shell-bash%203.2%2B-blue)
![dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)

---

## Why

Installing and fully removing a macOS app plus its CLI usually means hunting through `/Applications`, `~/Library`, hidden dotfiles, `~/.zshrc`, and the login keychain. Antigravity adds another layer: installation IDs, onboarding caches, a default project binding, an OAuth token, and a credential scope that can keep an old account or usage state alive after a reinstall.

`nolo-apps` finds those pieces, shows exactly what it found, and removes or rotates only what you confirm.

## Features

- **Interactive TUI.** Arrow keys, number keys `1`–`7`, or `q` to quit.
- **Live status header.** Shows CPU architecture, where the CLI and IDE are installed, and how many residual items remain.
- **Install** the Antigravity CLI, the Intel IDE, or both, with a progress bar.
- **Reset Antigravity machine ID.** Rotates the CLI/IDE installation IDs, the `jetski_state` installation UUID, onboarding state, default project binding, OAuth token, and the `gemini / antigravity` keychain credential. It does **not** touch Cursor.
- **Deep uninstall.** Removes the app, CLI binaries, the `agy` shim, dotfiles, caches, `~/Library` leftovers, identity files, keychain items, and Antigravity shell blocks.
- **Read-only scan.** Lists every residual path with its type and size, plus identity values, shell lines, keychain items, and where `agy` resolves from.
- **Dry run.** Prints every command it would run and executes none of them.
- **Scriptable.** Every action has a flag for use in shell scripts and automation.
- **Safe by default.** Deletes are listed and confirmed first. Shell files are backed up before they change.

## Requirements

- macOS (tested on Darwin 25.x)
- Bash 3.2 or newer (the default macOS shell works)
- `curl`, `hdiutil`, `xattr`, `sudo`, `security`: all present on a stock Mac

Nothing to install. Nothing to `pip install` or `brew install`.

## Quick start

### Install from PyPI (recommended)

```bash
pip install nolo-apps
nolo-apps
```

### Install from source

```bash
git clone https://github.com/festomanolo/nolo-apps.git
cd nolo-apps
chmod +x nolo-apps
./nolo-apps
```

Optional: put it on your `PATH` for use from anywhere:

```bash
mkdir -p ~/.local/bin
cp nolo-apps ~/.local/bin/nolo-apps
```

If `~/.local/bin` is not on your `PATH`, add this line to `~/.zshrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

## Usage

### Interactive menu

```
  NOLO-APPS v2.1.0 — macOS App & Residual Manager
  -------------------------------------------------------------
  Arch       : arm64
  CLI        : + INSTALLED /Users/you/.local/bin/agy
  IDE        : - NOT FOUND
  Residuals  : 0 (clean)

   > [1]  Install Everything      CLI + Intel IDE
      [2]  Install CLI Only        official install script
      [3]  Install IDE Only        Intel DMG
      [4]  Reset Machine ID        rotate Antigravity identity
      [5]  Deep Uninstall All      IDE + CLI + identity + shells
      [6]  Scan Residuals          read-only
      [7]  Exit
```

| Key | Action |
| --- | --- |
| `↑` / `↓` | Move the selection |
| `1`–`7` | Run that item immediately |
| `Enter` | Run the selected item |
| `d` | Toggle dry-run mode (shown as `[DRY-RUN]` in the header) |
| `q` | Quit |

### Command-line flags

| Flag | Effect |
| --- | --- |
| `--install-all` | Install the CLI, then the IDE |
| `--install-cli` | Install the CLI only |
| `--install-ide` | Install the IDE only (Intel build) |
| `--fresh` | Reset Antigravity identity, then install CLI and IDE |
| `--reset-machine-id`, `--reset` | Rotate Antigravity identity only (no install) |
| `--uninstall`, `--purge` | Deep uninstall, with confirmation |
| `--scan` | Scan for residuals; changes nothing |
| `--dry-run` | Print commands without running them. Combine with any action. |
| `-y`, `--yes` | Skip confirmation prompts |
| `-h`, `--help` | Show help |
| `--version` | Print the version |

Examples:

```bash
# Rotate Antigravity's local identity and sign out
./nolo-apps --reset-machine-id

# Rotate identity, then reinstall CLI + IDE
./nolo-apps --fresh -y

# Preview a full removal before doing it
./nolo-apps --dry-run --uninstall

# Audit a machine in CI or a setup script
./nolo-apps --scan

# Unattended reinstall
./nolo-apps --install-ide -y
```

## What `--reset-machine-id` changes

The reset is Antigravity-specific. It does not read or write Cursor's `storage.json`, `state.vscdb`, or `machineId`.

| Item | Action |
| --- | --- |
| `~/.gemini/antigravity-cli/installation_id` | Replaced with a new UUID |
| `~/.gemini/antigravity-cli/jetski_state.pbtxt` | `installation_uuid` rotated; cached `post_onboarding` block removed |
| `~/.gemini/antigravity-ide/installation_id` | Replaced with a new UUID |
| `~/.gemini/antigravity-cli/cache/onboarding.json` | Removed so onboarding runs again |
| `~/.gemini/antigravity-cli/cache/default_project_id.txt` | Removed |
| `~/.gemini/config/projects/default-cli-project.json` | Removed so a fresh default project is created |
| `~/.gemini/antigravity-cli/antigravity-oauth-token` | Removed if present |
| Keychain `gemini` / `antigravity` | Deleted |
| `~/Library/Application Support/antigravity/credential-user-scope` | Removed |
| Any Antigravity `.updaterId` | Rotated |

Safe Storage keychain items (`Antigravity Safe Storage`, `Antigravity IDE Safe Storage`) are left intact by reset; Deep Uninstall removes them.

After reset, sign in again with the account you want to use. This rotates local identity only. Quotas and rate limits can also be enforced server-side, by account, or by the content of your prompts and rules, so a local reset is not a guaranteed way around every limit.

## What gets removed

`--uninstall` shows this list before it does anything:

| Type | Paths |
| --- | --- |
| `APP` | `/Applications/Antigravity IDE.app`, `/Applications/Antigravity.app`, `~/Applications/Antigravity IDE.app`, `~/Applications/Antigravity.app` |
| `BINARY` | `~/.local/bin/agy`, `~/.local/bin/antigravity`, `~/.local/bin/agy-ide`, `~/.local/bin/antigravity-ide`, `/usr/local/bin/agy`, `/opt/homebrew/bin/agy`, and any other `agy`/`antigravity` found on `PATH` |
| `SHIM` | `~/.gitnolo/shims/agy` |
| `DATA` | `~/.gemini/antigravity-cli`, `~/.gemini/antigravity-ide`, `~/.gemini/antigravity`, `~/.gemini/bin`, `~/.gemini/logs/install.log`, `~/.cache/antigravity`, `~/.antigravity*`, `~/.config/antigravity`, `~/.local/share/antigravity` |
| `CONFIG` | `~/.gemini/config/projects/default-cli-project.json`, `~/.gemini/projects.json.*.tmp` |
| `LIBRARY` | Any `*antigravity*` entry within five levels of `~/Library`, including `~/Library/Application Support/antigravity` and recent-document entries |
| `IDENTITY` | Installation IDs, onboarding cache, default project binding, OAuth token, `credential-user-scope` |
| `SHELL` | `# Added by Antigravity*` blocks and their paired `export PATH=` line, `alias agy=...` lines, and `.gemini/bin` lines in `~/.zshrc`, `~/.zprofile`, `~/.profile`, `~/.bashrc`, `~/.bash_profile` |
| `KEYCHAIN` | `gemini / antigravity`, `Antigravity Safe Storage`, `Antigravity IDE Safe Storage` |

The shared `~/.gemini/config` directory is preserved: skills, plugins, MCP config, and other projects stay. Only Antigravity's default project file and stale `projects.json.*.tmp` files are removed.

Generic `~/.local/bin` PATH lines are intentionally kept because other tools use them. They do not make `agy` resolve once the binary and shim are gone.

Before editing a shell file, the script copies it to `<file>.nolo-bak` (or `<file>.nolo-bak.YYYYMMDD_HHMMSS` if a backup already exists).

## Safety model

1. **Preview first.** Scan and dry-run show what would change without changing it.
2. **Confirm before delete.** Uninstall and reset list every target and wait for `y`.
3. **Narrow matches.** Shell edits are limited to Antigravity marker blocks, `agy` aliases, `.gemini/bin` lines, and Antigravity PATH entries. Process kills match the exact app bundle path or the `agy`/`antigravity` binary names.
4. **Backups.** Shell files are copied to `.nolo-bak` before any edit.
5. **Exact keychain targets.** The script deletes only the listed Antigravity services and the `gemini / antigravity` account. It does not use a broad `gemini` match.
6. **Verified installers.** The CLI installer is downloaded to a temp file before it runs, so a failed download never executes partial code. The IDE image must contain `Antigravity IDE.app`, or the install stops.
7. **Clean failures.** Temp directories and mounted disk images are removed on error.

## How it works

- **Detection** uses `[ -d ]`, `[ -x ]`, `command -v`, `find`, and `security`. Nothing is cached.
- **Reset** generates fresh UUIDs with `uuidgen`, rewrites the identity files, removes cached onboarding/project/auth state, and deletes the `gemini / antigravity` keychain item.
- **IDE install** downloads the DMG to a temp directory, mounts it read-only at a temp mount point, copies the app to `/Applications`, clears `com.apple.quarantine` so Gatekeeper does not block launch, then detaches the image.
- **Uninstall** stops the app by bundle path, removes the scanned paths, cleans shell startup files, deletes the exact keychain items, and re-scans at the end. It reports anything left.

## Configuration

Edit the variables at the top of `nolo-apps`:

| Variable | Purpose |
| --- | --- |
| `DMG_URL` | IDE disk image URL (currently Antigravity 2.5.5, `darwin-x64`) |
| `CLI_URL` | CLI install script URL |
| `IDE_APP` | Application bundle name |

The IDE URL is pinned to a version. If it stops working, update `DMG_URL` to the current release.

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `agy` still resolves after uninstall | Run `--scan` again. A stale `~/.gitnolo/shims/agy`, another `agy` on `PATH`, or a shell alias is still present. Deep Uninstall removes the known shim and binaries. |
| Reset did not change usage limits | The local identity is new, but quotas can be server-side, account-based, or prompt/rules-based. Try a different account or wait for the limit window. |
| `Intel build on Apple Silicon` warning | The IDE runs under Rosetta 2. Install it with `softwareupdate --install-rosetta --agree-to-license`. |
| `sudo authentication failed` | Run from a real terminal. `sudo` needs a TTY for the password prompt. |
| `Could not download` | Check the network, then confirm `DMG_URL` or `CLI_URL` is current. |
| Scan lists something you want to keep | Remove it by hand, or edit the scan lists in the script. The uninstall prompt always shows the list first. |
| Keychain deletion fails | Unlock the login keychain in Keychain Access, then retry. |
| Menu looks garbled | Use a terminal with 256-color support (Terminal.app, iTerm2, Ghostty, WezTerm). |

## Project layout

```
nolo-apps/
├── nolo-apps              # canonical single Bash script
├── nolo_apps/
│   ├── cli.py             # console entry point
│   └── nolo-apps.sh       # packaged copy used by `pip install`
├── pyproject.toml
└── README.md
```

## Contributing

Small, focused pull requests are welcome.

1. Fork the repo and create a branch.
2. Run `bash -n nolo-apps` and `bash -n nolo_apps/nolo-apps.sh` to check syntax.
3. Test with `./nolo-apps --dry-run ...` before any real run.
4. Open a pull request that explains what changed and how you tested it.

Bug reports should include your macOS version, CPU architecture (`uname -m`), and the output of `./nolo-apps --scan`.

## License

No license file yet. Add one (for example MIT) before you accept outside contributions.
