# Exercise the staged package without touching Chocolatey, PATH or an existing profile.
param(
    [Parameter(Mandatory)][string]$Stage,
    [Parameter(Mandatory)][string]$WorkDir,
    [switch]$CheckStopRetry,
    [string]$Checkout
)
$ErrorActionPreference = 'Stop'
if ($CheckStopRetry) {
    if (-not $Checkout) { throw 'Provide -Checkout for the stop retry test.' }
    $Checkout = (Resolve-Path -LiteralPath $Checkout).Path
    $null = & (Join-Path $PSScriptRoot 'check-source.ps1') -Checkout $Checkout
}
$work = (New-Item -Type Directory -Path $WorkDir).FullName
$Stage = (Resolve-Path -LiteralPath $Stage).Path
$tools = Join-Path $work 'tools'
Copy-Item -LiteralPath (Join-Path $Stage 'tools') -Destination $tools -Recurse
$exe = Join-Path $tools 'scrolls.exe'
$zip = Join-Path $tools 'scrolls-v0.1.0-windows-amd64.zip'
$server = Join-Path $tools 'server\scrolls.exe'
$install = Join-Path $tools 'chocolateyInstall.ps1'
$uninstall = Join-Path $tools 'chocolateyUninstall.ps1'
$profileDir = Join-Path $work 'Scrolls-Chocolatey'
$expected = '208a5fa2c04fa9c0714c9494b6337fde790bb1ad3c2f4792fd583e6cfa84cf24'
$busy = '*busy or inaccessible*'

function Assert-Refusal([scriptblock]$Action, [string]$Pattern) {
    try { & $Action } catch {
        if ($_.Exception.Message -notlike $Pattern) { throw }
        return
    }
    throw "Expected refusal: $Pattern"
}
function Assert-Server {
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $server).Hash -ne $expected) {
        throw 'Unexpected installed server checksum.'
    }
}
function Invoke-ScrollsChecked([int]$Code, [string[]]$Arguments) {
    $text = & $exe @Arguments | Out-String
    if ($LASTEXITCODE -ne $Code) { throw "Unexpected exit $LASTEXITCODE for $Arguments" }
    return $text.Trim()
}

$previous = @{}
foreach ($name in 'LOCALAPPDATA','SCROLLS_AGENT_TOKEN','SCROLLS_HARNESS_TOKEN','SCROLLS_LISTEN','SCROLLS_MAX_ARTIFACT_MB','SCROLLS_DATA_DIR') {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name)
}
Push-Location $work
try {
    $env:LOCALAPPDATA = $work
    $env:SCROLLS_HARNESS_TOKEN = [guid]::NewGuid().ToString()
    $env:SCROLLS_AGENT_TOKEN = [guid]::NewGuid().ToString()
    $env:SCROLLS_LISTEN = '127.0.0.1:0'
    $env:SCROLLS_MAX_ARTIFACT_MB = '50'
    $env:SCROLLS_DATA_DIR = $null
    $bytes = [IO.File]::ReadAllBytes($zip)
    [IO.File]::WriteAllText($zip, 'invalid zip')
    Assert-Refusal { & $install } '*ZIP checksum mismatch*'
    if (Test-Path -LiteralPath $server) { throw 'Extracted before verification.' }
    [IO.File]::WriteAllBytes($zip, $bytes)
    Write-Output 'Checksum refusal PASS'

    # On a real upgrade Chocolatey can remove the old package before install.
    # In that case the installer commits by Move, just like a first install.
    $fault = Join-Path $tools 'interrupt.ps1'
    $original = [IO.File]::ReadAllText($install)
    $anchor = '[IO.File]::Move($temp, $target)'
    if (-not $original.Contains($anchor)) { throw 'Missing move commit point.' }
    [IO.File]::WriteAllText($fault, $original.Replace($anchor, "throw 'Interrupted before move'"))
    Assert-Refusal { & $fault } 'Interrupted before move'
    if (Test-Path -LiteralPath $server) { throw 'Published a partial server.' }
    if (Get-ChildItem -LiteralPath (Split-Path $server) -Filter '*.tmp') { throw 'Incomplete extraction.' }
    & $install
    Assert-Server
    Write-Output 'Interruption before move and retry PASS'
    if (Test-Path -LiteralPath $profileDir) { throw 'Install initialized a user profile.' }
    $null = Invoke-ScrollsChecked 5 @('status')
    $null = Invoke-ScrollsChecked 0 @('stop')
    $time = [IO.File]::GetLastWriteTimeUtc($server)

    # Interrupt a private copy of the script just before the atomic replacement.
    $anchor = '[IO.File]::Replace($temp, $target, [NullString]::Value)'
    if (-not $original.Contains($anchor)) { throw 'Missing commit point.' }
    [IO.File]::WriteAllText($fault, $original.Replace($anchor, "throw 'Interrupted before replacement'"))
    Assert-Refusal { & $fault } 'Interrupted before replacement'
    Assert-Server
    if ([IO.File]::GetLastWriteTimeUtc($server) -ne $time) { throw 'Replaced before commit.' }
    if (Get-ChildItem -LiteralPath (Split-Path $server) -Filter '*.tmp') { throw 'Incomplete extraction.' }
    & $install
    Assert-Server
    Write-Output 'Interruption before replacement and retry PASS'

    $occupied = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $occupied.Start()
    try {
        $null = Invoke-ScrollsChecked 1 @('start','--listen',$occupied.LocalEndpoint.ToString())
    } finally { $occupied.Stop() }
    $first = Invoke-ScrollsChecked 0 @('start')
    try {
        if ($first -notmatch '(?m)^Listen: 127\.0\.0\.1:(\d+)') { throw 'Missing port.' }
        $port = [int]$Matches[1]
        if ((Invoke-ScrollsChecked 0 @('start')) -ne $first) { throw 'Duplicate start.' }
        if ((Invoke-ScrollsChecked 0 @('status')) -ne $first) { throw 'State changed.' }
        foreach ($name in 'bin','versions') {
            if (Test-Path -LiteralPath (Join-Path $profileDir $name)) { throw 'Second managed installation.' }
        }
        Assert-Refusal { & $install } $busy
        Assert-Refusal { & $uninstall } $busy
        $null = Invoke-ScrollsChecked 0 @('status')
    } finally { $null = Invoke-ScrollsChecked 0 @('stop') }
    $null = Invoke-ScrollsChecked 0 @('stop')
    $null = Invoke-ScrollsChecked 3 @('status')
    $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
    try { $probe.Start() } finally { $probe.Stop() }
    $log = [IO.File]::ReadAllText((Join-Path $profileDir 'logs\server.log'))
    if ($log.Contains($env:SCROLLS_AGENT_TOKEN) -or $log.Contains($env:SCROLLS_HARNESS_TOKEN)) { throw 'Token disclosure.' }
    if (-not $log.Contains('server stopped cleanly')) { throw 'No graceful shutdown.' }
    Write-Output 'Start failure, repeat start, status, busy refusal, clean shutdown and released port PASS'
    & $uninstall

    if ($CheckStopRetry) {
        # Compile an isolated test launcher. Never add fault switches to the package.
        $source = Join-Path $work 'source'
        Copy-Item -LiteralPath (Join-Path $Stage 'source') -Destination $source -Recurse
        $main = Join-Path $source 'main_windows.go.txt'
        $code = [IO.File]::ReadAllText($main)
        $signal = 'windows.GenerateConsoleCtrlEvent(windows.CTRL_BREAK_EVENT, uint32(cmd.Process.Pid))'
        if (-not $code.Contains($signal)) { throw 'Missing signal call.' }
        $code = $code.Replace($signal, 'signalOnce(uint32(cmd.Process.Pid))')
        $code += @'

var first = true
func signalOnce(pid uint32) error {
    if first {
        first = false
        return windows.ERROR_INVALID_HANDLE
    }
    return windows.GenerateConsoleCtrlEvent(windows.CTRL_BREAK_EVENT, pid)
}
'@
        [IO.File]::WriteAllText($main, $code)
        $retry = (New-Item -ItemType Directory -Path (Join-Path $work 'retry')).FullName
        & (Join-Path $source 'build-launcher.ps1') -Checkout $Checkout -OutputDir $retry
        Copy-Item -LiteralPath (Split-Path $server) -Destination $retry -Recurse
        $exe = Join-Path $retry 'scrolls.exe'
        $initial = Invoke-ScrollsChecked 0 @('start')
        try {
            $null = Invoke-ScrollsChecked 1 @('stop')
            if ((Invoke-ScrollsChecked 0 @('status')) -ne $initial) { throw 'Lost running state.' }
        } finally { $null = Invoke-ScrollsChecked 0 @('stop') }
        $null = Invoke-ScrollsChecked 3 @('status')
        $log = [IO.File]::ReadAllText((Join-Path $profileDir 'logs\server.log'))
        if (-not $log.Contains('cannot request graceful shutdown')) { throw 'Expected signal failure.' }
        Write-Output 'Signal failure, running state and successful stop retry PASS'
    }

    Write-Output 'PASS'
} finally {
    Pop-Location
    foreach ($name in $previous.Keys) { [Environment]::SetEnvironmentVariable($name, $previous[$name]) }
}
