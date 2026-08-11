# win-pwsh Handbook

A practical guide to using the tools this profile sets up.

## Vi Mode (PSReadLine)

- **Insert mode** (beam cursor) — type normally
- **Normal mode** (block cursor) — press `Esc`

Same normal-mode commands as your zsh setup: `h`/`l`, `b`/`w`, `0`/`$`, `x`,
`dw`, `dd`, `ci"`, `i`/`a`, `I`/`A`.

## History

```
Up/Down     search history matching anywhere in the command
Ctrl-R      atuin — full history search with timestamps (if installed)
```

## Directory Navigation

```
z <partial-name>   zoxide — jump to your most-visited matching directory
zi                 zoxide interactive picker (fzf-powered)
```

## Fuzzy Find (PSFzf)

```
Ctrl-T      fuzzy find files
Ctrl-R      fuzzy history search
```

## direnv

Place a `.envrc` in a project directory — PSFzf/zoxide aside, `direnv`
auto-loads/unloads its variables on `cd`, same as the mac setup.

```
direnv allow    permit the current .envrc
direnv edit     open .envrc in $EDITOR, auto-allow on save
```

## Aliases and Functions

```
ll, lt, ls    eza-powered listing (icons, tree view) — falls back to
              Get-ChildItem + Terminal-Icons if eza isn't installed
cat, catp     bat-powered syntax highlighting — catp keeps the pager
rawcat        plain Get-Content, no highlighting
lg            lazygit
top           btop4win if installed, else a sorted Get-Process view
meminfo       memory usage summary
whatsmyip     public IP via ifconfig.me
copy          pipe stdin to the clipboard
```

## Scenarios

Check which scenario is active and switch it with:

```powershell
.\choose-scenario.ps1
```

The **mgmt-server** scenario ships commented-out stubs in
`profile/scenario.mgmt-server.ps1` for RSAT/AD imports and PSSession
helpers — uncomment and adjust them for your org's domain and jump hosts.

## Local overrides

Untracked, machine-specific config goes in `profile/local.ps1` — it's
dot-sourced last and ignored by git.
