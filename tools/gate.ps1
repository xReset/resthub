param([switch]$CheckRemote)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Compiler = Join-Path $PSScriptRoot "..\..\RoDev\tools\luau-compile.exe"
$manifestPath = Join-Path $Root "manifest.json"
if (!(Test-Path $manifestPath -PathType Leaf)) { throw "GATE FAIL missing manifest.json" }
$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
$Lua = @("loader.lua") + @($manifest.files.PSObject.Properties.Name | Where-Object { $_ -notlike "*.json" })
foreach ($required in @("hub.lua", "r3st_runtime.lua", "r3st_ui.lua", "r3st_errors.lua", "r3st_art.lua", "anims.lua", "admin.lua", "shaders.lua", "log.lua")) {
    if (!$manifest.files.PSObject.Properties[$required]) { throw "GATE FAIL missing dependency $required" }
}
foreach ($path in $Lua) {
    $full = Join-Path $Root ($path -replace '/', '\')
    if (!(Test-Path $full -PathType Leaf)) { throw "GATE FAIL missing $path" }
    & $Compiler --binary $full *> $null
    if ($LASTEXITCODE -ne 0) { throw "GATE FAIL compile $path" }
    & $Compiler --binary -O0 $full *> $null
    if ($LASTEXITCODE -ne 0) { throw "GATE FAIL compile -O0 $path" }
    Write-Host "COMPILE_OK $path default+-O0"
}
$loaderText = [IO.File]::ReadAllText((Join-Path $Root "loader.lua"))
$versionMatch = [regex]::Match($loaderText, 'local LOADER_VERSION = (\d+)')
if (!$versionMatch.Success) { throw "GATE FAIL missing loader version" }
if ($manifest.schema -ne 1 -or $manifest.minLoader -gt [int]$versionMatch.Groups[1].Value) {
    throw "GATE FAIL manifest schema/loader"
}
if ($manifest.revision -notmatch '^[0-9a-fA-F]{40}$') { throw "GATE FAIL manifest revision" }
foreach ($property in $manifest.files.PSObject.Properties) {
    $path = $property.Name
    $spec = $property.Value
    $full = Join-Path $Root ($path -replace '/', '\')
    if (!(Test-Path $full -PathType Leaf)) { throw "GATE FAIL manifest target $path" }
    $actual = (Get-FileHash $full -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $spec.sha256.ToLowerInvariant()) { throw "GATE FAIL hash $path" }
    Write-Host "HASH_OK $path"
}
$tracked = git -C $Root ls-files
$patterns = 'https?://[^\s"<>]*\.ts\.net(?:/[^\s"<>]*)?|gh[pousr]_[A-Za-z0-9]+|Authorization\s*[:=]\s*Bearer\s+[A-Za-z0-9._-]+|discord(?:app)?\.com/api/webhooks/|BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY|password\s*[:=]\s*(?!%s\b)[^\s\[]+'
# The one approved public address: the write-only error intake, in its one owning file.
$intake = 'local ENDPOINT = "https://discord-bot.tail380340.ts.net/hub-errors"'
$hits = foreach ($file in $tracked) {
    $full = Join-Path $Root $file
    if (Test-Path $full -PathType Leaf) {
        Select-String -Path $full -Pattern $patterns -AllMatches -CaseSensitive:$false |
            Where-Object { !($file -in @('r3st_errors.lua', 'tools/gate.ps1') -and $_.Line.Replace('$intake = ', '').Trim("'") -ceq $intake) }
    }
}
if ($hits) {
    $hits | ForEach-Object { Write-Host "SECRET_PATTERN_BLOCK $($_.Filename):$($_.LineNumber) [value omitted]" }
    throw "GATE FAIL possible secret"
}
Write-Host "SECRET_SCAN_OK"
$PrivacyGate = Join-Path $PSScriptRoot "..\..\RoDev\tools\audit_public_release.py"
& python $PrivacyGate --root $Root --manifest
if ($LASTEXITCODE -ne 0) { throw "GATE FAIL public privacy patterns" }
& python (Join-Path $PSScriptRoot "verify_revision.py")
if ($LASTEXITCODE -ne 0) { throw "GATE FAIL immutable revision bytes" }
python -m unittest discover -s (Join-Path $Root "tests") -v
if ($LASTEXITCODE -ne 0) { throw "GATE FAIL loader tests" }
if ($CheckRemote) {
    $urls = @(
        "https://raw.githubusercontent.com/xReset/resthub/main/loader.lua",
        "https://raw.githubusercontent.com/xReset/resthub/main/manifest.json"
    )
    foreach ($url in $urls) {
        $response = Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing
        if ($response.StatusCode -ne 200) { throw "GATE FAIL remote $url" }
        Write-Host "REMOTE_OK $url"
    }
}
Write-Host "RESTHUB_GATE_PASS"
