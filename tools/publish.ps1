# One-command release: sync canonical Potassium, commit executables, pin, gate, push, verify served bytes.
param(
    [string]$Release = (Get-Date -Format "yyyy-MM-dd.HHmm"),
    [string]$Source = (Join-Path $PSScriptRoot "..\..\Potassium"),
    [switch]$Push
)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$env:POTASSIUM_SOURCE = (Resolve-Path -LiteralPath $Source).ProviderPath  # the tests compare with what is released
$Sync = Join-Path $PSScriptRoot "sync-from-potassium.ps1"
function Invoke-Git { & git.exe -C $Root @args; if ($LASTEXITCODE -ne 0) { throw "git $args failed" } }

& $Sync -Source $Source -Release $Release
Invoke-Git add -A
git -C $Root diff --cached --quiet -- . ':!manifest.json'
if ($LASTEXITCODE -ne 0) { Invoke-Git commit -q -m "release: sync Hub $Release" }
$rev = (git -C $Root rev-parse HEAD).Trim()
# Pin to the executable-state commit (never the manifest commit).
& $Sync -Source $Source -Release $Release -Revision $rev
& powershell -NoProfile -File (Join-Path $PSScriptRoot "gate.ps1")
if ($LASTEXITCODE -ne 0) { throw "gate failed; nothing pushed" }
Invoke-Git add manifest.json
Invoke-Git commit -q -m "release: pin Hub $Release"
Write-Host "PINNED release=$Release revision=$rev"
if (!$Push) { Write-Host "Not pushed. Rerun with -Push or run: git -C $Root push"; exit 0 }
Invoke-Git push -q origin HEAD:main

# Verify every manifest file over the network at the immutable revision.
$manifest = Get-Content (Join-Path $Root "manifest.json") -Raw | ConvertFrom-Json
$tmp = [IO.Path]::GetTempFileName()
try {
    foreach ($p in $manifest.files.PSObject.Properties) {
        $url = "https://raw.githubusercontent.com/xReset/resthub/$rev/$($p.Name)"
        # A commit pushed a second ago can be missing from the raw host for a moment.
        for ($try = 1; ; $try++) {
            try { Invoke-WebRequest -Uri $url -UseBasicParsing -OutFile $tmp; break }
            catch { if ($try -ge 6) { throw }; Start-Sleep -Seconds 5 }
        }
        $got = (Get-FileHash $tmp -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($got -ne $p.Value.sha256) { throw "REMOTE HASH MISMATCH $($p.Name)" }
    }
} finally { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
Write-Host "REMOTE_VERIFY_OK files=$($manifest.files.PSObject.Properties.Count) revision=$rev"
