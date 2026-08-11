# win-pwsh

PowerShell 7 / Windows PowerShell 5.1 profile and Windows Terminal theming,
matching the ergonomics of [dotfiles](https://github.com/V01DL1NG/dotfiles)
(the macOS/zsh counterpart) — same velvet oh-my-posh theme, vi-mode editing,
fuzzy find, smart cd, modern CLI replacements, and git tooling.

Deploys under two explicit rights scenarios:

- **endpoint** — no admin rights. Tools install via Scoop (no admin ever
  required), no machine-wide changes.
- **mgmt-server** — admin rights available. Prefers winget, includes
  commented-out RSAT/AD/PSSession stubs to fill in for your org.

## Quick start

**New machine — one command:**

```powershell
irm https://raw.githubusercontent.com/V01DL1NG/win-pwsh/main/bootstrap.ps1 | iex
```

You'll be prompted to pick a scenario (endpoint or mgmt-server) on first run.

**Already have the repo:**

```powershell
.\choose-scenario.ps1      # pick or change which scenario this machine uses
.\install-all.ps1          # install tools, wire up the profile, theme Windows Terminal
.\update.ps1                # pull latest changes and re-apply your scenario
.\doctor.ps1                 # check your setup's health
```

## Structure

| File | Purpose |
|---|---|
| `platform.ps1` | Package manager detection (winget/Scoop), elevation/PS-version checks, `Install-Tool`, idempotent `$PROFILE` wiring |
| `choose-scenario.ps1` | Interactive endpoint/mgmt-server picker, `.scenario` marker |
| `install-all.ps1` | Orchestrates tool installs, module installs, profile wiring, terminal theming |
| `bootstrap.ps1` | Clone-and-run entry point |
| `update.ps1` | Pull + non-destructive re-apply |
| `doctor.ps1` | Health check |
| `profile/base.ps1` | Shared interactive profile — prompt, line editing, CLI tools, functions |
| `profile/functions.ps1` | Custom functions (`meminfo`, `whatsmyip`, `copy`, `top`) |
| `profile/scenario.endpoint.ps1` | No-admin-scenario additions |
| `profile/scenario.mgmt-server.ps1` | Admin-scenario additions (RSAT/AD stubs) |
| `profile/local.ps1` | Untracked, machine-specific overrides |
| `terminal/velvet.settings.snippet.json` | Windows Terminal color scheme + font |
| `terminal/apply-terminal-settings.ps1` | Non-destructive `settings.json` merge |

## Running the tests

```powershell
Install-Module -Name Pester -Scope CurrentUser -Force -SkipPublisherCheck
Invoke-Pester -Path .\tests -Output Detailed
```

See `HANDBOOK.md` for day-to-day usage of the tools this sets up.
