param(
    [Parameter(Mandatory)][string]$ReleaseDir,
    [Parameter(Mandatory)][string]$OutputDir,
    [Parameter(Mandatory)][string]$Checkout,
    [string]$GitHubCLI = 'gh'
)
$ErrorActionPreference = 'Stop'
$release = (Resolve-Path -LiteralPath $ReleaseDir).Path
$zipName = 'scrolls-v0.1.0-windows-amd64.zip'
$zip = Join-Path $release $zipName
$root = (Resolve-Path -LiteralPath $Checkout).Path
$revision = & (Join-Path $PSScriptRoot 'check-source.ps1') -Checkout $root
$zipHash = '02823c5f43836696308260b1bc402ca14e1f812ec0138a890cf6291f649af75a'
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash -ne $zipHash) { throw 'Wrong ZIP checksum.' }
foreach ($asset in $zipName, 'manifest.json', 'SHA256SUMS') {
    & $GitHubCLI attestation verify (Join-Path $release $asset) --repo Raxta/scrolls --signer-workflow Raxta/scrolls/.github/workflows/release.yml --source-ref refs/tags/v0.1.0 --source-digest $revision --deny-self-hosted-runners
    if ($LASTEXITCODE -ne 0) { throw "Invalid GitHub attestation for $asset" }
}
Push-Location $root
try {
    go run ./cmd/releasecheck v0.1.0 $revision windows-amd64 $release
    if ($LASTEXITCODE -ne 0) { throw 'Invalid ML-DSA-65 signature or release contents.' }
    $goVersion = go env GOVERSION
    if ($LASTEXITCODE -ne 0) { throw 'Go is unavailable.' }
} finally { Pop-Location }

# Use a new output directory. Only stage is packaged.
$out = (New-Item -ItemType Directory -Path $OutputDir).FullName
$build = (New-Item -ItemType Directory -Path (Join-Path $out 'build')).FullName
& (Join-Path $PSScriptRoot 'source\build-launcher.ps1') -Checkout $root -OutputDir $build
$launcher = Join-Path $build 'scrolls.exe'
$launcherHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $launcher).Hash.ToLowerInvariant()
# Reproduced from the public release checkout with the packaged launcher source.
if ($launcherHash -ne 'fb717816c20e53dc05723c0699d65e11a53c8a31c35fd690c70121ad26c88623') {
    throw 'Launcher mismatch. Check the v0.1.0 source, Go 1.27.4 and the launcher overlay.'
}
$stage = (New-Item -ItemType Directory -Path (Join-Path $out 'stage')).FullName
$tools = (New-Item -ItemType Directory -Path (Join-Path $stage 'tools')).FullName
$source = (New-Item -ItemType Directory -Path (Join-Path $stage 'source')).FullName
$server = (New-Item -ItemType Directory -Path (Join-Path $tools 'server')).FullName
foreach ($name in 'build-launcher.ps1', 'main_windows.go.txt', 'profile_windows.go.txt') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "source\$name") -Destination $source
}
foreach ($name in 'chocolateyBeforeModify.ps1', 'chocolateyUninstall.ps1') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "tools\$name") -Destination $tools
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scrolls.nuspec') -Destination $stage
Copy-Item -LiteralPath $launcher, $zip -Destination $tools
$stagedZip = Join-Path $tools $zipName
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $stagedZip).Hash -ne $zipHash) { throw 'ZIP changed during staging.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($stagedZip)
try {
    [IO.Compression.ZipFileExtensions]::ExtractToFile($archive.GetEntry('LICENSE'), (Join-Path $tools 'LICENSE.txt'))
    [IO.Compression.ZipFileExtensions]::ExtractToFile($archive.GetEntry('THIRD_PARTY_NOTICES.txt'), (Join-Path $tools 'THIRD_PARTY_NOTICES.txt'))
} finally { $archive.Dispose() }
# The release ZIP epoch can fall in 1979 when converted to local time.
foreach ($name in 'LICENSE.txt', 'THIRD_PARTY_NOTICES.txt') {
    [IO.File]::SetLastWriteTimeUtc((Join-Path $tools $name), [DateTime]::UtcNow)
}
[IO.File]::WriteAllText((Join-Path $server 'scrolls.exe.ignore'), "Use the Chocolatey launcher only.")
foreach ($file in 'tools\chocolateyInstall.ps1', 'VERIFICATION.txt') {
    $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $file))
    $path = Join-Path $tools ([IO.Path]::GetFileName($file))
    [IO.File]::WriteAllText($path, $text.Replace('@launcherHash@', $launcherHash).Replace('@goVersion@', $goVersion), [Text.UTF8Encoding]::new($true))
}
Write-Host "Verified staging directory: $stage"
Write-Host "Launcher SHA-256: $launcherHash"
