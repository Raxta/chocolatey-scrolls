param(
    [Parameter(Mandatory)][string]$ReleaseDir,
    [Parameter(Mandatory)][string]$OutputDir,
    [Parameter(Mandatory)][string]$Checkout,
    [string]$GitHubCLI = 'gh'
)
$ErrorActionPreference = 'Stop'
$release = (Resolve-Path -LiteralPath $ReleaseDir).Path
$zipName = 'scrolls-v0.1.2-windows-amd64.zip'
$zip = Join-Path $release $zipName
$root = (Resolve-Path -LiteralPath $Checkout).Path
$revision = & (Join-Path $PSScriptRoot 'check-source.ps1') -Checkout $root
$zipHash = 'b2bf9ae513e2ff6cd965ee8c8f37aa97b1600202c1f126a9dddfa8e1180c92cb'
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash -ne $zipHash) { throw 'Wrong ZIP checksum.' }
foreach ($asset in $zipName, 'manifest.json', 'SHA256SUMS') {
    & $GitHubCLI attestation verify (Join-Path $release $asset) --repo Raxta/scrolls --signer-workflow Raxta/scrolls/.github/workflows/release.yml --source-ref refs/tags/v0.1.2 --source-digest $revision --deny-self-hosted-runners
    if ($LASTEXITCODE -ne 0) { throw "Invalid GitHub attestation for $asset" }
}
Push-Location $root
try {
    go run -mod=readonly ./cmd/releasecheck v0.1.2 $revision windows-amd64 $release
    if ($LASTEXITCODE -ne 0) { throw 'Invalid ML-DSA-65 signature or release contents.' }
} finally { Pop-Location }

# Use a new output directory. Only stage is packaged.
$out = (New-Item -ItemType Directory -Path $OutputDir).FullName
$stage = (New-Item -ItemType Directory -Path (Join-Path $out 'stage')).FullName
$tools = (New-Item -ItemType Directory -Path (Join-Path $stage 'tools')).FullName
foreach ($name in 'chocolateyBeforeModify.ps1', 'chocolateyInstall.ps1', 'chocolateyUninstall.ps1') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "tools\$name") -Destination $tools
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'scrolls.nuspec') -Destination $stage
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'VERIFICATION.txt'), $zip -Destination $tools
[IO.File]::WriteAllText((Join-Path $tools 'scrolls.package'), 'chocolatey')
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
Write-Host "Verified staging directory: $stage"
