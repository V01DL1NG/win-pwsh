# Windows Terminal / PowerShell Profile — Design

## Context

The user has spent the last two years on macOS/Linux and has a mature dotfiles
setup (`~/code/dotfiles`) built around zsh, oh-my-posh (a custom "velvet"
purple/lavender theme), eza, bat, fzf, zoxide, atuin, direnv, vi-mode
keybindings, and a layered profile/role system (`choose-profile.sh`,
`role.sh`, idempotent setup scripts, `doctor.sh` health checks).

They've now started a job at a company that leans heavily on Windows for IT
admin work, and want an equivalent PowerShell + Windows Terminal setup —
matching the mac setup's ergonomics and visual identity where tooling allows,
adapted to Windows where it doesn't.

**Key constraint:** the user has no admin rights on their daily endpoint, but
does have admin rights on a separate management server. The setup must
support both as distinct, explicitly-chosen scenarios rather than assuming
one rights model.

## Goals

- A PowerShell profile (targeting both PowerShell 7 and Windows PowerShell
  5.1) with the same core ergonomics as the zsh setup: prompt, vi-mode
  editing, syntax highlighting/autosuggestions, fuzzy find, smart cd, modern
  CLI replacements, git tooling.
- A Windows Terminal color scheme + font matching the mac "velvet" palette.
- A bootstrap/install flow that works under two distinct rights scenarios —
  **endpoint** (no admin) and **mgmt-server** (admin) — chosen explicitly,
  not auto-assumed.
- Mirrors the shape of the existing dotfiles repo (bootstrap script,
  orchestrated installer, health check, non-destructive updater) so the two
  repos feel like siblings.

## Non-goals

- tmux or any terminal multiplexer — no native Windows build exists outside
  WSL/Cygwin/MSYS2, and Windows Terminal's native tabs/panes cover the same
  need here.
- Jamf-specific tooling (`jamflogs`) — no Windows equivalent, dropped rather
  than replaced.
- WSL-based tooling of any kind — this is a native Windows/PowerShell setup.

## Repo layout

```
win-pwsh/
  bootstrap.ps1                 # entry point: irm <url> | iex — clones/updates repo, runs install-all.ps1
  install-all.ps1               # orchestrates install for the chosen scenario
  choose-scenario.ps1           # interactive picker: endpoint | mgmt-server (writes .scenario marker)
  update.ps1                    # git pull + re-apply current scenario, non-destructive
  doctor.ps1                    # health check: modules present, profile wired up, WT settings applied
  platform.ps1                  # shared helpers: winget/scoop detection, elevation check, PS-version check
  velvet.omp.json               # oh-my-posh theme (copied verbatim from the mac dotfiles repo)
  profile/
    base.ps1                    # shared content, loaded on both scenarios, both PS7 and 5.1
    scenario.endpoint.ps1       # no-admin additions
    scenario.mgmt-server.ps1    # admin/RSAT/AD additions
    local.ps1                   # git-ignored, machine-specific overrides, dot-sourced last if present
  terminal/
    velvet.settings.snippet.json   # color scheme + font fragment for Windows Terminal
    apply-terminal-settings.ps1    # merges snippet into live settings.json, backs up original
  README.md
  HANDBOOK.md
```

`.scenario` is a small marker file recording which scenario is active on this
machine, so `update.ps1` and `doctor.ps1` know what to re-apply/check without
re-prompting — analogous to `role.sh status` in the dotfiles repo.

## Bootstrap & scenario flow

- `bootstrap.ps1` is the curl-and-run equivalent
  (`irm https://raw.githubusercontent.com/.../bootstrap.ps1 | iex`): clones
  or updates the repo into `~/code/win-pwsh`, then calls `install-all.ps1`.
- `install-all.ps1 -Scenario endpoint|mgmt-server` — if `-Scenario` isn't
  passed, it calls `choose-scenario.ps1` for an interactive prompt (mirrors
  `choose-profile.sh`).
- **Package manager strategy** (`platform.ps1`): try `winget` first
  (per-user scope works without admin on modern Win10/11); if unavailable or
  blocked, fall back to **Scoop** (installs entirely under
  `%USERPROFILE%`, no admin ever required). This fallback is the safe
  default for the endpoint scenario. On mgmt-server, winget is preferred
  since admin rights are available there and machine-wide installs (e.g.
  RSAT) may be wanted.
- Both `$PROFILE` targets are wired: PowerShell 7's `CurrentUserAllHosts`
  profile and Windows PowerShell 5.1's profile both dot-source
  `profile/base.ps1`, then the matching scenario file. `base.ps1` guards
  PS7-only features (e.g. predictive IntelliSense plugins) behind
  `$PSVersionTable.PSVersion.Major -ge 7` so 5.1 degrades gracefully instead
  of erroring.

## Core profile content (`profile/base.ps1`)

Shared across both scenarios and both PowerShell versions unless noted.

| Mac equivalent | Windows implementation |
|---|---|
| oh-my-posh + velvet theme | Same tool, same theme file: `oh-my-posh init pwsh --config <path> \| Invoke-Expression`. Auto-downloads `velvet.omp.json` from this repo's raw URL if missing, mirroring the zshrc fallback pattern. |
| vi-mode, cursor shape, `KEYTIMEOUT` | `Set-PSReadLineOption -EditMode Vi`, `-ViModeIndicator Cursor` for beam/block cursor swap on mode change |
| zsh-syntax-highlighting | `Set-PSReadLineOption -Colors @{...}` mapped from the existing `ZSH_HIGHLIGHT_STYLES` hex values |
| zsh-autosuggestions | `Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView` (PS7 only; skipped on 5.1) |
| history-substring-search (↑/↓) | `Set-PSReadLineKeyHandler -Key UpArrow/DownArrow -Function HistorySearchBackward/Forward` — works on both PS7 and 5.1 |
| eza / `ll`, `lt`, `ls` | `eza` via winget/scoop if installed; falls back to `Get-ChildItem` + **Terminal-Icons** module otherwise |
| bat / `cat`, `catp`, `rawcat` | Same pattern: `bat` aliased to `cat`, `Get-Content` kept available as `rawcat` |
| fzf + `FZF_DEFAULT_OPTS` (velvet colors) | **PSFzf** module, `Set-PsFzfOption` for Ctrl+T/Ctrl+R/Alt+C, reusing the same color string |
| zoxide | `Invoke-Expression (& { (zoxide init powershell \| Out-String) })` |
| atuin | `Invoke-Expression (& { (atuin init powershell \| Out-String) })` |
| direnv | `Invoke-Expression (& { (direnv hook pwsh \| Out-String) })` |
| lazygit (`lg`), git aliases | posh-git for git tab-completion only (its prompt rendering disabled — oh-my-posh owns the prompt); `lg` function wraps `lazygit` |
| `btop` → `top` | `btop4win` via winget if installed; else a `top` function wrapping `Get-Process \| Sort-Object CPU -Descending` |
| `meminfo` | Rewritten using `Get-CimInstance Win32_OperatingSystem` |
| `whatsmyip`, `cls`, `copy` | `whatsmyip` via `Invoke-RestMethod ifconfig.me/ip`; `cls` is already native; `copy` pipes stdin into `Set-Clipboard` |
| `jamflogs` | Dropped — Jamf/macOS-specific, no Windows equivalent |
| `~/.zshrc_local` local overrides | `profile/local.ps1`, git-ignored, dot-sourced last if present |
| tmux | Not ported — no native Windows build outside WSL/Cygwin/MSYS2; Windows Terminal's native tabs/panes cover the same need |

## Scenario-specific content

- **`scenario.endpoint.ps1`**: no-admin-safe additions only. No RSAT/AD
  assumptions. Tool installs favor Scoop.
- **`scenario.mgmt-server.ps1`**: mirrors the `roles/work.zsh` pattern —
  commented-out stubs for RSAT/AD module imports (`Import-Module
  ActiveDirectory`), PSSession helpers (`New-PSSession`,
  `Enter-PSSession` shortcuts), and an elevated-shell launch shortcut.
  Left as stubs (like the proxy config in `work.zsh`) since exact module
  names/endpoints are org-specific and unknown at design time.

## Windows Terminal integration

- `terminal/velvet.settings.snippet.json` holds a custom **"Velvet" color
  scheme** using the same hex values as the zsh syntax-highlighting/fzf
  palette (bg `#0E050F`, fg `#EFDCF9`, accents `#341948` / `#69307A` /
  `#7FD5EA` / `#E4F34A`), plus a font fragment (`FiraCode Nerd Font`,
  matching `font-config.sh` on the mac side).
- `apply-terminal-settings.ps1` merges this into the live `settings.json`
  (located under
  `$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_*\LocalState\settings.json`)
  — adds the scheme to the `schemes` array, sets it plus the font on the
  default profile. Backs up the original file first; only merges, never
  overwrites unrelated profiles or keybindings.
- No keybinding changes — Windows Terminal's defaults are left alone.

## Maintenance scripts

- `doctor.ps1` — checks: required modules installed, `$PROFILE` files exist
  and source `profile/base.ps1`, oh-my-posh + velvet theme present, Windows
  Terminal settings contain the Velvet scheme, which scenario is active.
  Mirrors `doctor.sh`'s ✓/✗ report style.
- `update.ps1` — `git pull`, then re-runs the installer for whatever
  scenario `.scenario` currently records, non-destructively (skips
  already-installed tools).

## Open questions for implementation time

- Exact winget package IDs for FiraCode Nerd Font and btop4win need
  verification when scripts are written (winget package IDs occasionally
  change/get renamed).
- Whether to host `velvet.omp.json` as a copy in this repo (source of
  truth diverges from mac dotfiles) or fetch from the mac dotfiles repo's
  raw URL (single source of truth, but couples the two repos). Leaning
  toward a copy in this repo, since the two machines may drift
  independently — to be confirmed during implementation.
