# Apps Setup · Ubuntu 5.8.1

A single-file Bash installer and uninstaller for Ubuntu 24.04 LTS on amd64. Use the same keyboard checklist on a workstation or over SSH. The seven categories cover system utilities, terminal tools, shell and appearance, development, containers and AI, browsers, and desktop utilities.

## Quick start

Run as your regular user. Review [the launcher](install.sh) and [the installer](ubuntu-setup.sh) before running code from the network.

**Local Ubuntu machine**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/milyarderpro/apps-setup/main/install.sh)
```

**Remote Ubuntu server** — replace `user@host` with your SSH destination.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/milyarderpro/apps-setup/main/install.sh) --remote user@host
```

**Inventory only** — remove `--remote user@host` to inspect the local computer.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/milyarderpro/apps-setup/main/install.sh) --remote user@host --check
```

The launcher uses Bash process substitution to preserve keyboard input. It downloads the [latest public release](https://github.com/milyarderpro/apps-setup/releases/latest) and its SHA-256 checksum, verifies the file and deletes the temporary directory on exit. A missing or mismatched release stops the launcher. Both release files come from the same repository. The checksum detects mismatches and does not independently authenticate the publisher.

If you prefer to keep a local copy, download `ubuntu-setup.sh` and `ubuntu-setup.sh.sha256` from the same release, then run the following in their directory.

```bash
sha256sum -c ubuntu-setup.sh.sha256 && bash ubuntu-setup.sh
```

Use a UTF-8 terminal of at least 46 columns by 13 rows. A larger window shows more categories. The target needs Bash 5, system Python 3 for removal and install records, Ubuntu 24.04 amd64 and sudo access for system changes. Remote use needs OpenSSH with connection sharing and a working SSH login. Use an SSH config alias for a custom port, as in `--remote user@my-vps`.

The interface runs on the client. The inventory and installation run on the target. The client reuses an installed [Gum](https://github.com/charmbracelet/gum) or tries to fetch the [0.17.0 Linux x86_64 release](https://github.com/charmbracelet/gum/releases/tag/v0.17.0) into a private temporary directory, verifying a pinned SHA-256 digest before extraction. Bash draws the interactive checklist with Gum-styled headings. If Gum is unavailable, built-in terminal styling takes over. The client removes its temporary files on normal exit. The text-only check skips Gum and does not install packages or request sudo.

## One checklist, two modes

**Install and Uninstall both start with zero selected items.** Press Tab to switch. Each mode remembers its own selection until you exit or rescan. Use the arrows, Home, End or Page Up/Down to navigate, Space to toggle one item and D to clear the current selection. Enter with nothing selected has no effect. Esc exits.

### Install

- **✓** Installed. The row is locked.
- **☐** Available or partial. Choose the tools you need.
- **☒** Selected. **A** selects all eligible installs, including desktop applications and Docker.
- **–** Protected. Inspect this setup manually.

Enter shows a confirmation. Only Y installs. N, Enter or Esc returns to the list.

### Uninstall

Press Tab to see installed applications, protected entries and detected **leftovers**. There is no Select All in this mode. Press Space on each item you want to remove, then Enter to review the exact packages and recognized paths on the target. Scroll the preview with the arrow keys. The size estimate covers known user files, excluding package downloads and system storage.

**Clean removal starts enabled.** This may permanently delete local profiles, credentials, conversations, browser data, caches, shell history or Docker volumes. Back up anything important and stop the applications first. Press Space in the preview to retain data. This skips leftover-only entries and removes packages without requesting a purge. Package managers can still change their own files or create snapshots. N, Enter or Esc returns to your selection. **Y confirms the entire selection immediately**, including items below the visible preview. Scroll to review them first. Press Enter after results to scan again.

### Scope and limits

- Removal runs on the selected machine. APT, Snap, services and machine-wide Docker storage can affect the whole machine. The installer checks known user locations in the target account's home. It does not revoke cloud tokens or erase remote accounts.
- APT removal is simulated and blocked when it would remove unselected packages or change unrelated dependencies. System Python, protected packages, shared prerequisites and ambiguous providers are retained. There is no blanket autoremove. The Python entry covers optional development packages only.
- Managed Zsh removal backs up the profile, retains unrelated settings and changes the login shell before removing Zsh. Unrecognized profiles and local modifications may block removal. Multiple NVM versions, global npm tools or shared data can require manual review.
- Docker cleanup requires a verified local default data root and stopped containers. It can erase **all** data under `/var/lib/docker`, including local databases. Mounted paths and custom roots are blocked. External bind sources, shared containerd storage, external volume services and accounts in the docker group are not deleted.
- Detection covers catalog APT packages, Ghostty Snap, known native installer paths, NVM, and recognized user npm/pnpm layouts. Older installations are detected without a manifest. Unrecognized paths, modified repositories, shared services, backups, logs and unrelated projects may remain. Review any errors before retrying. Removal is not transactional.
- Installation snapshots in `~/.local/state/ubuntu-setup/manifests/` record detected versions, packages, known file metadata and shell/service changes. They are not a full filesystem audit. Removal uses a fixed set of paths rather than executing manifest content. Backups and removal logs remain under the same state directory. Treat shell profile backups as private.

## Before confirming

- Selected tools can require other packages. Zsh needs Git, Python, Fzf and font tools. Both pnpm and 9Router need npm. If npm is missing, also select Node.js.
- The Zsh bundle installs Oh My Zsh, Powerlevel10k, MesloLGS NF, zsh-z, fzf-tab, autosuggestions and syntax highlighting. It changes the login shell to Zsh. Unknown custom profiles are protected. Managed profile changes are backed up. Use `--fonts` locally if your SSH terminal needs the fonts.
- Docker CE includes Compose and Buildx and starts at boot. **The docker group grants root-level access to the account and its agents.** Use `--no-docker-group` to skip granting access. This option preserves existing memberships. Sign in again to activate new permissions.
- [9Router](https://github.com/decolua/9router) is under **Containers & AI**. It installs in the default global npm prefix using the package’s Node.js version requirements. Select **9Router + boot service** to start it now and on every boot before login. Older Apps Setup installations may show a migration or service repair option. Stop any manually running copy and disable desktop autostart first, then select it again to reuse the package. Open [the dashboard](http://127.0.0.1:20128/dashboard) on that machine. Check `systemctl --user status apps-setup-9router.service`. Uses the default NVM runtime or system Node. Setup enables user lingering with sudo. This lets other enabled user services start before login too. Uninstall removes the managed service but leaves the shared linger setting intact. Clean removal deletes `~/.9router`, including the database, provider credentials and local runtime. Press **Space** in the removal preview to keep them.
- RoxyBrowser uses the vendor’s latest Linux amd64 download. If the server refuses the download, you can supply an official package explicitly for a local run with `ROXYBROWSER_DEB="$HOME/Downloads/your-file.deb" bash install.sh`. Replace the filename with the trusted download. Package name and architecture checks do not authenticate a file. Clean removal targets only directories named `RoxyBrowser` or `roxybrowser` under `~/.config`, `~/.cache`, `~/.local/share` and `~/.local/state`. Custom profile locations and cloud data remain untouched.
- Ghostty uses a classic Snap. Its default theme is written only when the config is absent. Chrome, 1Browser and [RoxyBrowser](https://roxybrowser.com/download) use vendor packages. When detected during APT setup, a known erroneous 1Browser source pointing to Google's Chrome repository is moved to a disabled file. Review 1Browser updates separately.
- NVM, uv and Hermes use upstream installers. New uv installations use the installer’s default directory. Existing working installations are left in place. Review their sources before deploying. Hermes runs its noninteractive installer. Model credentials, GitHub login and Telegram setup remain manual.
- The installer does not perform a full system upgrade, remove deselected applications, create a Projects folder or reboot. Third-party package installers and dependencies can make their own changes.

## Headroom AI

Select **Headroom AI + boot service** in Containers & AI. Stop any manual proxy on port 8787 first. Setup installs uv if needed and uses `uv tool install --python 3.13 --with pip "headroom-ai[proxy,code]"`. A compatible existing uv tool in the default location is reused. Select **repair** to add missing code compression or pip and restore the boot service. Standard installations keep the optional ML extra if already selected. Setup protects custom requirements it cannot safely rewrite. Custom units, other providers, deployment directories and occupied ports can appear as protected.

The user service listens only on `127.0.0.1:8787`, restarts on failure and disables the anonymous beacon. It enables lingering for boot before login, which also applies to other enabled user services. It leaves Tailscale, 9Router and AI clients unchanged. Configure clients separately.

### Using Headroom with 9Router

Keep systemd in charge of the proxy. In 9Router, point Headroom at `http://127.0.0.1:8787` on the same host and enable **Compress context**. Keep clients pointed at 9Router. The code extra provides AST compression. 9Router uses pip to detect the installed extras.

Avoid starting the proxy or switching extras from the 9Router dashboard. These controls can launch another proxy on the same port and report an early exit. If that happens, check the existing service before making changes.

- Verify code support with `journalctl --user -u apps-setup-headroom.service --no-pager | grep -i Code-Aware | tail -2`.
- Check with `curl -fsS http://127.0.0.1:8787/livez` or `systemctl --user status apps-setup-headroom.service`.
- Update with `uv tool upgrade headroom-ai && systemctl --user restart apps-setup-headroom.service`.
- Removal disables the managed service and uninstalls the uv tool. Clean also removes `~/.headroom`, `~/.cache/headroom` and `~/.config/headroom`. Press **Space** in the preview to keep data. Shared uv, Python and lingering stay in place.

## Migrating 9Router and pnpm

Run the launcher as the account that owns the tools. Select entries under **Install** with Space, then confirm with Enter and Y. Scanning alone changes no packages.

- **migrate** installs the latest package in the active global npm prefix. **duplicate** reuses an existing copy there. Setup verifies the package and launcher before removing the recognized old npm copy under `~/.local`. If npm already uses `~/.local`, no migration is needed.
- **repair** updates the managed 9Router service. Setup checks port readiness before retiring the old package. If startup fails it attempts to restore the previous unit and leaves the old package in place. A new npm copy may remain for retry. Custom units are protected. Migration does not delete `~/.9router` or change Tailscale.
- Multiple copies can block uninstall to protect shared data. Resolve a recognized duplicate under **Install** first. Copies belonging to other Node versions are not automatically deleted.
- Use a writable global prefix. For NVM, use the same default Node version in your shell and at boot. If the new default lacks 9Router, the service can fall back to a single installed NVM copy. Before changing Node versions, migrate global tools or reinstall them under the new default.

### Updating a tool

Check `npm prefix -g` in your usual shell. Use the command for the desired tool.

```bash
npm i -g 9router@latest --prefer-online && systemctl --user restart apps-setup-9router.service
npm i -g pnpm@latest
uv self update
```

## Coding agents

### Codex CLI and ChatGPT Desktop

Select either or both under **Containers & AI**. Both start unchecked. Sign in manually after installation. Setup does not open the app, enable a boot service or require Node.js for these entries.

- **Codex CLI** uses [OpenAI’s standalone installer](https://learn.chatgpt.com/docs/codex/cli) without prompts. Run `codex` in a new terminal. Use `codex update` if supported by your release. Existing npm installations are skipped. For an npm installation, update with `npm i -g @openai/codex@latest`.
- **Codex CLI · repair** tests Bubblewrap user namespaces without sudo and reuses the existing CLI. Setup installs missing Bubblewrap support. If Ubuntu restricts user namespaces and the probe fails, it uses the distribution’s `bwrap-userns-restrict` AppArmor profile. This system-wide rule applies to Bubblewrap and remains after CLI removal. The global namespace restriction stays unchanged. Custom policies or container restrictions may require manual review. Restart an existing Codex server via `/daemon`.
- **ChatGPT Desktop + Codex** uses the [official Linux preview](https://learn.chatgpt.com/docs/linux/linux-app) for Ubuntu amd64. The download is about 516 MiB and varies by version. The package configures an APT repository. Update with `sudo apt update && sudo apt install --only-upgrade chatgpt`. Open ChatGPT from the applications menu or run `chatgpt` in a graphical session on the target machine. An SSH session can install it without opening a desktop.

Close both tools before removal. **Keep data** retains settings and sessions. Clean desktop removal purges the APT package and recognized Electron profiles. Clean CLI removal targets known Codex state, including credentials and chat history, only when Desktop is absent or also being removed. It preserves worktrees, skills and unknown files. Review the listed paths. Custom launchers, custom paths, multiple providers and system-wide npm copies may need manual review.

### OpenCode and Claude Code

Select **OpenCode CLI** and **Claude Code CLI** independently under **Containers & AI**. For just these two, select the missing tools with **Space**, then press **Enter** and **Y**. Already installed tools are skipped. A conflicting non-executable launcher is marked protected. The script leaves it in place for manual inspection.

- [OpenCode](https://opencode.ai/docs/) uses its standalone v2 installer with `--no-modify-path`. A new installation gets a symlink under `~/.local/bin` pointing to `~/.opencode/bin/opencode`.
- [Claude Code](https://code.claude.com/docs/en/setup) uses the native installer and its `~/.local/bin/claude` launcher.

The installers run as the target user. No Node.js setup is required for these two entries. New installations are checked with `--version` before being reported as successful. The check-only inventory detects executables without launching the agents. Start a new terminal and run `opencode --version` or `claude --version`. Login and provider configuration are separate. If you maintain a custom shell profile, make sure it includes `~/.local/bin` in PATH.

## Options

Run `bash ubuntu-setup.sh --help` for all switches. Combine these with `--remote user@host` as needed.

- `--check` prints detected status. It does not test every application's runtime or credentials.
- `--no-docker`, `--no-docker-group` and `--no-zsh` limit system changes.
- `--zsh-only`, `--fonts` and `--updater-only` select a single maintenance scope. Choose one.
- `--fix-path` offers a separate login shell repair when needed. Inspect your profile before selecting it.
- `--menu` and `--all` open the checklist. Both still start empty and require confirmation.

Progress and verification run per item. The target prints its log path under `~/.local/state/ubuntu-setup/` or the configured XDG state directory. Review logs for sensitive information before sharing. A failed item does not prevent independent items from running. Correct errors and rerun the inventory. A nonzero exit signals a failure or interruption.

## Add an application

Edit `catalog()` in the script. Put one line under the relevant category. The first package name doubles as the unique identifier.

```bash
add_app 'Example tool' example-package
```

Add more APT names on the same line for a bundle. The installer will request only missing components. For a custom source, define two functions and register them.

```bash
add_custom example 'Example' check_example install_example 'curl ca-certificates'
```

The check receives the row index and must not change the system. Return 0 for installed, 1 for missing, 2 for partial, 3 for protected, 4 for migration or 5 for duplicate. The installer receives the same index and should return zero on success. It runs after missing APT dependencies are installed. The check runs again for verification. Define functions before the final call to main. Validate edits with `bash -n ubuntu-setup.sh`, then test on a disposable Ubuntu machine before deployment.

For an APT entry, the corresponding uninstall action is automatic. For a custom installer, add a matching provider detector and approved data paths to the embedded Python removal engine. Unknown installers have no automatic deletion rights. Regression tests in `tests/` use temporary homes and a disposable Ubuntu container.
