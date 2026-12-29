param(
    [Parameter(Mandatory)][string]$Checkout,
    [Parameter(Mandatory)][string]$OutputDir
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Checkout).Path
$out = (Resolve-Path -LiteralPath $OutputDir).Path
$map = @{}
$utf8 = [Text.UTF8Encoding]::new($false)

# Overlay only the package hooks. The release checkout stays unchanged.
function Set-LauncherOverlay([string]$File, [hashtable]$Changes, [string]$Target = $File) {
    $src = Join-Path $root $File
    $text = [IO.File]::ReadAllText($src).Replace([string][char]13, '')
    foreach ($key in $Changes.Keys) {
        if (-not $text.Contains($key)) { throw "Unexpected source in $File" }
        $text = $text.Replace($key, $Changes[$key])
    }
    $dest = Join-Path $out ([IO.Path]::GetFileName($Target))
    [IO.File]::WriteAllText($dest, $text, $utf8)
    $map[(Join-Path $root $Target)] = $dest
}

Set-LauncherOverlay 'internal/managed/paths.go' @{
    'os.Getenv("LOCALAPPDATA"), "Scrolls"' = 'os.Getenv("LOCALAPPDATA"), "Scrolls-Chocolatey"'
}
Set-LauncherOverlay 'internal/managed/settings.go' @{
    'return loadInstallation(root, false)' = 'return loadChocolatey(root, false)'
}
Set-LauncherOverlay 'internal/managed/launch.go' @{
    'return filepath.Join(c.Root, "versions", c.Installation.Tag, executableName())' = 'return launcher'
    'cmd.SysProcAttr = detached()' = 'cmd.SysProcAttr = chocolateyConsole()'
}
Set-LauncherOverlay 'internal/managed/stop.go' @{
    '[]string{installedRecord, installingRecord, removingRecord}' = '[]string{filepath.Join("config", "profile.json")}'
}
Set-LauncherOverlay 'cmd/scrolls/cmd_start.go' @{
    'managed.LockInstallation(ctx)' = 'managed.ChocolateyStartLock(ctx)'
    'Run scrolls install from an extracted release.' = 'Run scrolls start to initialize the Chocolatey profile.'
} 'cmd/chocolatey/cmd_start.go'
# The launcher never serves web content. The portable executable embeds the UI.
Set-LauncherOverlay 'web/embed.go' @{ '//go:embed dist/*' = '//go:embed embed.go' }
$map[(Join-Path $root 'cmd/chocolatey/cmd_stop.go')] = Join-Path $root 'cmd/scrolls/cmd_stop.go'
$map[(Join-Path $root 'cmd/chocolatey/main_windows.go')] = Join-Path $PSScriptRoot 'main_windows.go.txt'
$map[(Join-Path $root 'internal/managed/chocolatey_windows.go')] = Join-Path $PSScriptRoot 'profile_windows.go.txt'
$overlay = Join-Path $out 'overlay.json'
[IO.File]::WriteAllText($overlay, (ConvertTo-Json @{ Replace = $map }), $utf8)
$saved = @{}
foreach ($name in 'CGO_ENABLED', 'GOARCH', 'GOOS', 'GOWORK', 'GOFLAGS') {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}
Push-Location $root
try {
    $env:CGO_ENABLED = '0'
    $env:GOARCH = 'amd64'
    $env:GOOS = 'windows'
    $env:GOWORK = 'off'
    $env:GOFLAGS = ''
    go build -trimpath -buildvcs=false -mod=readonly -ldflags '-s -w' -overlay $overlay -o (Join-Path $out 'scrolls.exe') ./cmd/chocolatey
    if ($LASTEXITCODE -ne 0) { throw 'Cannot build the Chocolatey launcher' }
} finally {
    Pop-Location
    foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
}
