<#
batcave bootstrap for Windows. This file contains NO secrets.

  powershell -ExecutionPolicy Bypass -File install.ps1 [-Role desktop|hub|compute|micro] [-Device name]
  # or, without downloading first:
  irm https://raw.githubusercontent.com/cxbrucewayen/batcave-bootstrap/main/install.ps1 | iex

1. Installs with winget: Git, Node.js LTS, GitHub CLI, chezmoi.
2. GitHub login (browser) -> clones the private batcave repo.
3. Unlocks the vault with the master password (typed by the user, never by an AI).
4. Applies the configuration and runs a health check.
Safe to re-run at any time.

Exit codes: 0 done, 3 the user must do something (see message) then run again, other = error.
#>
param(
    [string]$Repo = 'cxbrucewayen/batcave',
    [ValidateSet('', 'desktop', 'hub', 'compute', 'micro')][string]$Role = '',
    [string]$Device = ''
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$MinChezmoi = [version]'2.75.0'
$Bin = Join-Path $HOME '.local\bin'

function Say([string]$m) { Write-Host "`n==> $m" -ForegroundColor Cyan }

function Update-SessionPath {
    $parts = @(
        [Environment]::GetEnvironmentVariable('Path', 'Machine'),
        [Environment]::GetEnvironmentVariable('Path', 'User'),
        $Bin
    ) | Where-Object { $_ }
    $env:Path = $parts -join ';'
}

function Test-Command([string]$name) { [bool](Get-Command $name -ErrorAction SilentlyContinue) }

function Get-VersionFrom([string]$text) {
    if ($text -match '(\d+)\.(\d+)\.(\d+)') { return [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])" }
    return [version]'0.0.0'
}

function Install-WithWinget([string]$id, [string]$verb = 'install') {
    if (-not (Test-Command 'winget')) {
        throw 'winget not found. Install "App Installer" from the Microsoft Store, then run this again.'
    }
    Say "winget $verb $id"
    winget $verb --id $id --exact --silent --accept-source-agreements --accept-package-agreements
    Update-SessionPath
}

function Install-Batcave {
    Update-SessionPath
    New-Item -ItemType Directory -Force -Path $Bin | Out-Null

    if (-not (Test-Command 'git')) { Install-WithWinget 'Git.Git' }

    $nodeOk = $false
    if (Test-Command 'node') { $nodeOk = (Get-VersionFrom (node --version)).Major -ge 20 }
    if (-not $nodeOk) { Install-WithWinget 'OpenJS.NodeJS.LTS' }

    if (-not (Test-Command 'gh')) { Install-WithWinget 'GitHub.cli' }

    if (-not (Test-Command 'chezmoi')) {
        Install-WithWinget 'twpayne.chezmoi'
    } elseif ((Get-VersionFrom (chezmoi --version)) -lt $MinChezmoi) {
        Install-WithWinget 'twpayne.chezmoi' 'upgrade'
    }

    foreach ($c in 'git', 'node', 'gh', 'chezmoi') {
        if (-not (Test-Command $c)) { throw "$c is still missing after installing. Open a new PowerShell window and run this again." }
    }
    if ((Get-VersionFrom (chezmoi --version)) -lt $MinChezmoi) { throw "chezmoi $MinChezmoi or newer is required." }

    $isGitHub = -not ($Repo -match '^(file://|[A-Za-z]:[\\/]|\\\\|/|\.)')
    if ($isGitHub) {
        gh auth status -h github.com *> $null
        if ($LASTEXITCODE -ne 0) {
            Say 'Sign in to GitHub: a one-time code appears below. Open https://github.com/login/device (phone is fine), enter it and authorize.'
            gh auth login -h github.com -p https -w
            if ($LASTEXITCODE -ne 0) { Write-Host 'GitHub login was not completed. Run this installer again afterwards.'; $script:Code = 3; return }
        } else {
            Say 'GitHub: already signed in'
        }
        gh auth setup-git -h github.com | Out-Null
    }

    # Role/device reach the chezmoi config template through env vars (see home/.chezmoi.toml.tmpl).
    $hasConfig = Test-Path (Join-Path $HOME '.config\chezmoi\chezmoi.toml')
    if ($Role) { $env:BATCAVE_ROLE = $Role }
    if ($Device) { $env:BATCAVE_DEVICE = $Device }
    elseif ([Console]::IsInputRedirected -and -not $hasConfig) { $env:BATCAVE_DEVICE = $env:COMPUTERNAME }
    if (-not $env:BATCAVE_ROLE -and [Console]::IsInputRedirected -and -not $hasConfig) {
        throw 'No terminal to ask questions. Pass -Role desktop|hub|compute|micro (and optionally -Device name).'
    }

    $src = (chezmoi source-path 2>$null)
    if ($src -and (Test-Path $src)) {
        Say 'batcave repo already on this PC, pulling the latest version'
        chezmoi git -- pull --ff-only --quiet
        if ($LASTEXITCODE -ne 0) { throw 'git pull failed (local changes?). Run: cave status' }
        chezmoi init
        if ($LASTEXITCODE -ne 0) { throw 'chezmoi init (regenerate config) failed' }
    } else {
        Say 'Downloading the batcave repo'
        chezmoi init $Repo
        if ($LASTEXITCODE -ne 0) { throw 'chezmoi init failed' }
    }

    $wt = (git -C (chezmoi source-path) rev-parse --show-toplevel).Trim()
    $cave = Join-Path $wt 'cli\cave.mjs'
    if (-not ((Test-Path $cave) -and (Test-Path (Join-Path $wt 'vault')))) {
        throw "chezmoi on this PC already manages another repo ($wt). batcave cannot share it yet."
    }

    # Same as home/dot_local/bin/cave.cmd.tmpl, so `cave` works before the first apply.
    $shim = "@echo off`nrem batcave: shim for the cave CLI (managed by chezmoi)`nnode `"$cave`" %*`n"
    # Only bootstrap the shim; afterwards chezmoi owns it (git may check templates out with CRLF).
    if (-not (Test-Path (Join-Path $Bin 'cave.cmd'))) {
        [IO.File]::WriteAllText((Join-Path $Bin 'cave.cmd'), $shim, [Text.Encoding]::ASCII)
    }

    Say 'Unlocking the vault (master password)'
    node $cave unlock
    switch ($LASTEXITCODE) {
        0 { }
        2 { throw 'Wrong master password. Run this installer again.' }
        3 {
            Write-Host "`nNext step needs YOU: open a new PowerShell window and run:" -ForegroundColor Yellow
            Write-Host "  & `"$Bin\cave.cmd`" unlock" -ForegroundColor Yellow
            Write-Host 'Type the master password at the prompt (it is not shown). Then run this installer again.' -ForegroundColor Yellow
            $script:Code = 3
            return
        }
        default { throw 'Unlock failed.' }
    }

    Say 'Applying configuration'
    chezmoi apply
    if ($LASTEXITCODE -ne 0) { throw "chezmoi apply failed. Run: & `"$Bin\cave.cmd`" doctor" }

    Say 'Health check'
    node $cave doctor
    $rc = $LASTEXITCODE
    if ($rc -eq 0) {
        Write-Host "`nbatcave installed. Open a NEW terminal so the cave command and environment variables are available." -ForegroundColor Green
    }
    $script:Code = $rc
}

# Exit code lives in a script variable: PowerShell functions also "return" everything native
# commands print, so a return value would be polluted.
$script:Code = 1
try {
    Install-Batcave
} catch {
    Write-Host "`nERROR: $($_.Exception.Message)" -ForegroundColor Red
    $script:Code = 1
}
# When run with -File, set the process exit code. When run via `irm | iex`, don't close the user's window.
if ($PSCommandPath) { exit $script:Code } else { $global:LASTEXITCODE = $script:Code }
