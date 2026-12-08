# =============================================================================
# context-monitor.ps1  (claude-hygiene)
#
# Windows PowerShell version of context-monitor.sh. Shows how full your Claude
# Code context window is and warns you once it crosses 40%.
# Works in Windows PowerShell 5.1 and PowerShell 7+. No extra installs needed.
#
# -----------------------------------------------------------------------------
# WIRE IT UP AS A STATUS LINE (install.ps1 can do this for you)
# In %USERPROFILE%\.claude\settings.json:
#
#   "statusLine": {
#     "type": "command",
#     "command": "powershell -NoProfile -ExecutionPolicy Bypass -File C:/Users/YOU/.claude/scripts/context-monitor.ps1",
#     "padding": 0
#   }
#
# OR AS A STOP HOOK (silent under the threshold, warns above it):
#
#   "hooks": {
#     "Stop": [
#       {
#         "hooks": [
#           { "type": "command", "command": "powershell -NoProfile -ExecutionPolicy Bypass -File C:/Users/YOU/.claude/scripts/context-monitor.ps1 -Hook" }
#         ]
#       }
#     ]
#   }
#
# OPTIONAL SETTINGS (environment variables)
#   CLAUDE_CONTEXT_WINDOW     Window size in tokens. Default: what Claude Code
#                             reports, else 200000. Use 1000000 for 1M models.
#   CLAUDE_CONTEXT_WARN_PCT   Warning threshold in percent. Default: 40.
#
# This file is plain ASCII on purpose: Windows PowerShell 5.1 misreads emoji in
# script files saved without a BOM, so the icons are built from code points.
# =============================================================================

param(
    [switch]$Hook
)

$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$WarnIcon  = [char]::ConvertFromUtf32(0x26A0) + [char]0xFE0F
$GreenIcon = [char]::ConvertFromUtf32(0x1F7E2)

$Threshold = 40
if ($env:CLAUDE_CONTEXT_WARN_PCT -match '^\d+$') { $Threshold = [int]$env:CLAUDE_CONTEXT_WARN_PCT }

function Get-Prop($Obj, [string]$Name) {
    if ($null -eq $Obj) { return $null }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Get-UsedTokens($Usage) {
    if ($null -eq $Usage) { return $null }
    $total = [double]0
    foreach ($k in 'input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens') {
        $v = Get-Prop $Usage $k
        if ($null -ne $v) { $total += [double]$v }
    }
    return $total
}

$raw = ''
try { $raw = [Console]::In.ReadToEnd() } catch { }
$data = $null
if ($raw) {
    try { $data = $raw | ConvertFrom-Json } catch { $data = $null }
}

$cw    = Get-Prop $data 'context_window'
$pct   = Get-Prop $cw 'used_percentage'
$used  = Get-UsedTokens (Get-Prop $cw 'current_usage')
$win   = Get-Prop $cw 'context_window_size'
$model = Get-Prop (Get-Prop $data 'model') 'display_name'
if (-not $model) { $model = Get-Prop (Get-Prop $data 'model') 'id' }
if (-not $model) { $model = 'Claude' }

# Fallback: read the last assistant turn's usage from the transcript.
$transcript = Get-Prop $data 'transcript_path'
if ($null -eq $pct -and $null -eq $used -and $transcript -and (Test-Path -LiteralPath $transcript)) {
    $lines = @(Get-Content -LiteralPath $transcript -Tail 500 -Encoding UTF8)
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        $entry = $null
        try { $entry = $lines[$i] | ConvertFrom-Json } catch { continue }
        if ($null -eq $entry) { continue }
        if ((Get-Prop $entry 'isSidechain') -eq $true) { continue }
        $msg = Get-Prop $entry 'message'
        if ($msg -is [string]) { continue }
        $usage = Get-Prop $msg 'usage'
        if ($null -ne $usage) {
            $used = Get-UsedTokens $usage
            break
        }
    }
}

# Window size: your override wins, then what Claude Code reports, then 200k.
$window = [double]200000
if ($env:CLAUDE_CONTEXT_WINDOW -match '^\d+$' -and [double]$env:CLAUDE_CONTEXT_WINDOW -gt 0) {
    $window = [double]$env:CLAUDE_CONTEXT_WINDOW
} elseif ($null -ne $win -and [double]$win -gt 0) {
    $window = [double]$win
}

if ($null -ne $used) {
    $pctInt = [int][math]::Floor($used * 100 / $window)
} elseif ($null -ne $pct) {
    $pctInt = [int][math]::Floor([double]$pct)
} else {
    if (-not $Hook) { Write-Output "$model | Context: waiting for first reply" }
    exit 0
}

function Format-K([double]$n) {
    if ($n -ge 1000000 -and ($n % 1000000) -eq 0) { return ('{0}M' -f [int]($n / 1000000)) }
    return ('{0}k' -f [int][math]::Floor($n / 1000))
}

$warning = "$WarnIcon CONTEXT AT $pctInt%: Consider running /compact or starting a fresh session with REVISION_SPEC.md to prevent context rot."

if ($pctInt -ge $Threshold) {
    if ($Hook) {
        Write-Output (@{ systemMessage = $warning } | ConvertTo-Json -Compress)
    } else {
        Write-Output $warning
    }
} elseif (-not $Hook) {
    if ($null -ne $used) {
        Write-Output ("$GreenIcon $model | Context $pctInt% ({0}/{1})" -f (Format-K $used), (Format-K $window))
    } else {
        Write-Output "$GreenIcon $model | Context $pctInt%"
    }
}

exit 0
