# Windows PowerShell 5.1 compatibility guards.
#
# This dev/CI machine only has PowerShell 7, so PS 5.1-only breakage cannot be
# executed here. What CAN be checked here is that the constructs which are
# known to break on 5.1 are absent from the source, which is what these tests
# do — by parsing every .ps1 file in the repo rather than grepping text, so
# comments and unrelated matches never produce false results.

BeforeAll {
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

    function Get-ScriptAst {
        param([Parameter(Mandatory)] [string] $Path, [Parameter(Mandatory)] [ref] $Tokens)
        $errors = $null
        return [System.Management.Automation.Language.Parser]::ParseFile($Path, $Tokens, [ref]$errors)
    }

    # Only paths *below* the repo root are inspected for dot-directories:
    # the repo root itself may well live under one (a .claude worktree, say),
    # and matching against the absolute path would silently skip every file
    # and leave the tests below passing vacuously.
    $rootPrefix = $script:repoRoot.TrimEnd([char]47, [char]92)
    $script:repoScripts = @(
        Get-ChildItem -Path $repoRoot -Recurse -Filter '*.ps1' -File | Where-Object {
            $_.FullName.Substring($rootPrefix.Length) -notmatch '[\\/]\.[^\\/]+[\\/]'
        }
    )
}

Describe 'the compatibility scan itself' {
    It 'actually finds the repo scripts to scan' {
        # Guard against the scan silently matching nothing, which would make
        # every other test in this file pass without inspecting anything.
        $repoScripts.Count | Should -BeGreaterThan 10
        $repoScripts.Name | Should -Contain 'install-all.ps1'
        $repoScripts.Name | Should -Contain 'base.ps1'
    }
}

Describe 'Join-Path calls are Windows PowerShell 5.1 compatible' {
    It 'has no Join-Path call with more than two path arguments' {
        # The 3+ argument form binds -AdditionalChildPath, which only exists in
        # PowerShell 6+. On Windows PowerShell 5.1 — the default shell on most
        # Windows machines, and what `irm ... | iex` runs under — it fails with
        # "A positional parameter cannot be found that accepts argument ...",
        # taking down install-all.ps1/doctor.ps1 on the very first run.
        $offenders = [System.Collections.Generic.List[string]]::new()

        foreach ($file in $repoScripts) {
            $tokens = $null
            $ast = Get-ScriptAst -Path $file.FullName -Tokens ([ref]$tokens)
            $calls = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -eq 'Join-Path'
            }, $true)

            foreach ($call in $calls) {
                $elements = $call.CommandElements
                $positional = 0
                for ($i = 1; $i -lt $elements.Count; $i++) {
                    $element = $elements[$i]
                    if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                        if ($element.ParameterName -like 'Additional*') {
                            $offenders.Add("$($file.Name):$($call.Extent.StartLineNumber) uses -$($element.ParameterName)")
                        }
                        continue
                    }
                    $previous = $elements[$i - 1]
                    $isNamedValue = $previous -is [System.Management.Automation.Language.CommandParameterAst] -and
                                    -not $previous.Argument
                    if (-not $isNamedValue) { $positional++ }
                }

                if ($positional -gt 2) {
                    $offenders.Add("$($file.Name):$($call.Extent.StartLineNumber) has $positional path arguments: $($call.Extent.Text)")
                }
            }
        }

        $offenders -join "`n" | Should -BeNullOrEmpty
    }
}

Describe 'ANSI escapes are Windows PowerShell 5.1 compatible' {
    It 'uses no backtick-e escape sequence in any string literal' {
        # Built from [char]96 so this test file itself contains no literal
        # backtick-e and therefore cannot flag itself. The backtick-e escape
        # was added in PowerShell 6; on 5.1 it degrades to a bare 'e',
        # producing invalid ANSI strings that make Set-PSReadLineOption throw
        # on every shell start. [char]27 works on both.
        $needle = "$([char]96)e"
        $stringKinds = @('StringLiteral', 'StringExpandable', 'HereStringLiteral', 'HereStringExpandable')
        $offenders = [System.Collections.Generic.List[string]]::new()

        foreach ($file in $repoScripts) {
            $tokens = $null
            Get-ScriptAst -Path $file.FullName -Tokens ([ref]$tokens) | Out-Null
            foreach ($token in $tokens) {
                if ($stringKinds -contains $token.Kind.ToString() -and $token.Text.Contains($needle)) {
                    $offenders.Add("$($file.Name):$($token.Extent.StartLineNumber): $($token.Text)")
                }
            }
        }

        $offenders -join "`n" | Should -BeNullOrEmpty
    }
}
