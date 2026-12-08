# =============================================================================
# install.ps1  (claude-hygiene)
#
# Windows installer. Runs in the built-in Windows PowerShell 5.1 or in
# PowerShell 7+. No Git Bash, WSL, jq, or Python needed.
#   1. Backs up %USERPROFILE%\.claude\settings.json to settings.json.bak
#   2. Installs context-monitor.ps1 (and context-monitor.sh, for Git Bash
#      users) to %USERPROFILE%\.claude\scripts\
#   3. Merges your choice of "stable" or "locked" update mode into
#      settings.json without touching any of your other settings
#   4. Optionally wires the context monitor in as your status line
#   5. Prints the manual steps for Claude Desktop / Web / Cowork
#
# Usage (from the repo folder):
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
#   .\install.ps1 -Mode stable -StatusLine yes     (no prompts)
#
# Respects CLAUDE_CONFIG_DIR if you keep Claude Code config somewhere else.
# This file is plain ASCII on purpose so Windows PowerShell 5.1 reads it right.
# =============================================================================

param(
    [ValidateSet('', 'stable', 'locked', 'skip')]
    [string]$Mode = '',
    [ValidateSet('', 'yes', 'no')]
    [string]$StatusLine = ''
)

$ErrorActionPreference = 'Stop'

function Write-Ok([string]$Msg)   { Write-Host "  [ok] $Msg" -ForegroundColor Green }
function Write-Fail([string]$Msg) { Write-Host "  [x] $Msg" -ForegroundColor Red; exit 1 }

function Set-Prop($Obj, [string]$Name, $Value) {
    if ($Obj.PSObject.Properties[$Name]) {
        $Obj.$Name = $Value
    } else {
        $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
    }
}

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$RepoDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if ($env:CLAUDE_CONFIG_DIR) { $ClaudeDir = $env:CLAUDE_CONFIG_DIR } else { $ClaudeDir = Join-Path $env:USERPROFILE '.claude' }
$Settings   = Join-Path $ClaudeDir 'settings.json'
$ScriptsDir = Join-Path $ClaudeDir 'scripts'

Write-Host ''
Write-Host 'claude-hygiene installer (Windows)' -ForegroundColor White
Write-Host "  Claude Code config folder: $ClaudeDir"
Write-Host ''

# --- 1. Backup -------------------------------------------------------------
New-Item -ItemType Directory -Force -Path $ClaudeDir  | Out-Null
New-Item -ItemType Directory -Force -Path $ScriptsDir | Out-Null

if (Test-Path -LiteralPath $Settings) {
    $bak = "$Settings.bak"
    if (Test-Path -LiteralPath $bak) {
        $oldBak = "$bak." + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Move-Item -LiteralPath $bak -Destination $oldBak
        Write-Ok ("Kept your previous backup as " + (Split-Path -Leaf $oldBak))
    }
    Copy-Item -LiteralPath $Settings -Destination $bak
    Write-Ok 'Backed up settings.json to settings.json.bak'
} else {
    [System.IO.File]::WriteAllText($Settings, "{}`n", $Utf8NoBom)
    Write-Ok 'No settings.json yet, created an empty one'
}

# Validate before touching anything.
$rawSettings = [System.IO.File]::ReadAllText($Settings)
if ([string]::IsNullOrWhiteSpace($rawSettings)) { $rawSettings = '{}' }
try {
    $data = $rawSettings | ConvertFrom-Json
} catch {
    Write-Fail 'settings.json is not valid JSON. Fix it (or restore settings.json.bak) and re-run. Nothing was changed.'
}
if ($null -eq $data -or $data -isnot [System.Management.Automation.PSCustomObject]) {
    Write-Fail 'settings.json must contain a JSON object ({ ... }). Nothing was changed.'
}

# --- 2. Install the monitor scripts -----------------------------------------
$MonitorPs1 = Join-Path $ScriptsDir 'context-monitor.ps1'
Copy-Item -LiteralPath (Join-Path $RepoDir 'scripts\context-monitor.ps1') -Destination $MonitorPs1 -Force
Copy-Item -LiteralPath (Join-Path $RepoDir 'scripts\context-monitor.sh')  -Destination (Join-Path $ScriptsDir 'context-monitor.sh') -Force
Write-Ok "Installed context monitor to $ScriptsDir"

# --- 3. Choose update mode ---------------------------------------------------
if (-not $Mode) {
    Write-Host ''
    Write-Host 'How should Claude Code handle updates?' -ForegroundColor White
    Write-Host '  1) stable  Only take updates that have been out about a week. Good default.'
    Write-Host '             (Also removes a previous lock, if you set one.)'
    Write-Host '  2) locked  Freeze your current version. Use this right after rolling back'
    Write-Host '             a bad release. Remember to switch back to stable in 7 to 10 days.'
    Write-Host '  3) skip    Leave update settings alone.'
    $choice = Read-Host '  Choose 1, 2, or 3 [1]'
    switch ($choice) {
        { $_ -eq '' -or $_ -eq '1' -or $_ -eq 'stable' } { $Mode = 'stable'; break }
        { $_ -eq '2' -or $_ -eq 'locked' }               { $Mode = 'locked'; break }
        default                                           { $Mode = 'skip' }
    }
}

# --- 4. Status line ----------------------------------------------------------
if (-not $StatusLine) {
    Write-Host ''
    $sl = Read-Host '  Show the live context meter as your Claude Code status line? [Y/n]'
    if ($sl -match '^[Nn]') { $StatusLine = 'no' } else { $StatusLine = 'yes' }
}

# Forward slashes work in PowerShell and survive the bash shell Claude Code
# uses on Windows to run commands.
$StatusCmd = 'powershell -NoProfile -ExecutionPolicy Bypass -File "' + ($MonitorPs1 -replace '\\', '/') + '"'

# --- 5. Merge ----------------------------------------------------------------
$lockKeys = @('DISABLE_AUTOUPDATER', 'DISABLE_UPDATES')

if ($Mode -eq 'stable') {
    Set-Prop $data 'autoUpdatesChannel' 'stable'
    $envObj = $data.PSObject.Properties['env']
    if ($envObj -and $envObj.Value -is [System.Management.Automation.PSCustomObject]) {
        foreach ($k in $lockKeys) { $envObj.Value.PSObject.Properties.Remove($k) }
        if (@($envObj.Value.PSObject.Properties).Count -eq 0) { $data.PSObject.Properties.Remove('env') }
    }
} elseif ($Mode -eq 'locked') {
    $envObj = $data.PSObject.Properties['env']
    if (-not $envObj -or $envObj.Value -isnot [System.Management.Automation.PSCustomObject]) {
        Set-Prop $data 'env' ([PSCustomObject]@{})
    }
    foreach ($k in $lockKeys) { Set-Prop $data.env $k '1' }
}

if ($StatusLine -eq 'yes') {
    Set-Prop $data 'statusLine' ([PSCustomObject][ordered]@{ type = 'command'; command = $StatusCmd; padding = 0 })
}

$json = $data | ConvertTo-Json -Depth 50

# Round-trip check: never write something we can't read back.
try { $null = $json | ConvertFrom-Json } catch { Write-Fail 'Merge produced invalid JSON. Nothing was changed.' }

[System.IO.File]::WriteAllText($Settings, $json + "`n", $Utf8NoBom)

switch ($Mode) {
    'stable' { Write-Ok 'Update channel set to stable (lock removed if there was one)' }
    'locked' { Write-Ok 'Updates locked at your current version' }
    default  { Write-Ok 'Update settings left alone' }
}
if ($StatusLine -eq 'yes') { Write-Ok 'Status line now runs the context monitor' }

# --- 6. Next steps -----------------------------------------------------------
Write-Host ''
Write-Host 'Done. Next steps:' -ForegroundColor White
Write-Host @"

  1. Restart Claude Code so it picks up the new settings.

  2. Claude Desktop / claude.ai / Cowork (these can't be scripted):
     - Open Settings > Profile, find the personal preferences box, and paste
       the prompt from:  app-and-cowork\profile-preferences.md
     - In each Project, open Project Instructions and paste the prompt from:
       app-and-cowork\project-instructions.md

  3. VS Code users: open the Extensions panel, find the Claude Code extension,
     click its gear icon, and uncheck "Auto Update". Otherwise VS Code can
     reinstall a newer version over your rollback.

  4. Session going sideways? Use the recovery prompts in prompts\ (Step 1 in
     the old chat, Step 2 in a fresh one).

  Rolling back a bad release: docs\ROLLBACK-AND-UPDATES.md
  Undo everything: Copy-Item "$Settings.bak" "$Settings" -Force

"@
