# Exercise the staged package without touching Chocolatey, PATH or an existing profile.
param(
    [Parameter(Mandatory)][string]$Stage,
    [Parameter(Mandatory)][string]$WorkDir
)
$ErrorActionPreference = 'Stop'
$work = (New-Item -Type Directory -Path $WorkDir).FullName
$Stage = (Resolve-Path -LiteralPath $Stage).Path
$tools = Join-Path $work 'tools'
Copy-Item -LiteralPath (Join-Path $Stage 'tools') -Destination $tools -Recurse
$exe = Join-Path $tools 'scrolls.exe'
$zip = Join-Path $tools 'scrolls-v0.1.2-windows-amd64.zip'
$marker = Join-Path $tools 'scrolls.package'
$install = Join-Path $tools 'chocolateyInstall.ps1'
$uninstall = Join-Path $tools 'chocolateyUninstall.ps1'
$profileDir = Join-Path $work 'Scrolls-Chocolatey'
$expected = '48b760574e0049163cd233a11ba99b1e4205df7725c998ed6a3b734077868699'
$busy = '*busy or inaccessible*'

function Assert-Refusal([scriptblock]$Action, [string]$Pattern) {
    try { & $Action } catch {
        if ($_.Exception.Message -notlike $Pattern) { throw }
        return
    }
    throw "Expected refusal: $Pattern"
}
function Assert-Executable {
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash -ne $expected) {
        throw 'Unexpected installed server checksum.'
    }
}
function Invoke-ScrollsChecked([int]$Code, [string[]]$Arguments) {
    # Windows PowerShell wraps expected stderr output in ErrorRecord objects.
    $ErrorActionPreference = 'Continue'
    $text = & $exe @Arguments 2>&1 | Out-String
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
    if (Get-ChildItem -LiteralPath $tools -Recurse -File -Filter '*.exe') {
        throw 'Unexpected executable outside the release ZIP.'
    }
    if ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($marker)) -cne 'chocolatey') {
        throw 'Missing or incorrect package marker.'
    }
    [IO.File]::WriteAllText($marker, 'homebrew')
    Assert-Refusal { & $install } '*Invalid Scrolls package marker*'
    if (Test-Path -LiteralPath $exe) { throw 'Installed without Chocolatey mode.' }
    [IO.File]::WriteAllText($marker, 'chocolatey')
    Write-Output 'Invalid package marker refusal PASS'

    $bytes = [IO.File]::ReadAllBytes($zip)
    [IO.File]::WriteAllText($zip, 'invalid zip')
    Assert-Refusal { & $install } '*ZIP checksum mismatch*'
    if (Test-Path -LiteralPath $exe) { throw 'Extracted before verification.' }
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
    if (Test-Path -LiteralPath $exe) { throw 'Published a partial server.' }
    if (Get-ChildItem -LiteralPath $tools -Filter '*.tmp') { throw 'Incomplete extraction.' }
    & $install
    Assert-Executable
    Write-Output 'Interruption before move and retry PASS'
    if (Test-Path -LiteralPath $profileDir) { throw 'Install initialized a user profile.' }
    if ((Invoke-ScrollsChecked 0 @('--version')) -cne 'scrolls v0.1.2 (revision d4aa474386369b092efeadd4990477bf0b562dff)') {
        throw 'Incorrect release version.'
    }
    if ((Invoke-ScrollsChecked 5 @('status')) -notlike '*scrolls start*') { throw 'Missing Chocolatey profile mode.' }
    $null = Invoke-ScrollsChecked 0 @('stop')
    foreach ($action in 'install','uninstall','rollback','update','update --check') {
        if ((Invoke-ScrollsChecked 1 ($action.Split(' '))) -notlike '*choco upgrade scrolls*') {
            throw "Missing Chocolatey guidance: $action"
        }
    }
    if (Test-Path -LiteralPath $profileDir) { throw 'Profile created before start.' }
    Write-Output 'Release revision, package commands and absent profile PASS'
    $time = [IO.File]::GetLastWriteTimeUtc($exe)

    # Interrupt a private copy of the script just before the atomic replacement.
    $anchor = '[IO.File]::Replace($temp, $target, [NullString]::Value)'
    if (-not $original.Contains($anchor)) { throw 'Missing commit point.' }
    [IO.File]::WriteAllText($fault, $original.Replace($anchor, "throw 'Interrupted before replacement'"))
    Assert-Refusal { & $fault } 'Interrupted before replacement'
    Assert-Executable
    if ([IO.File]::GetLastWriteTimeUtc($exe) -ne $time) { throw 'Replaced before commit.' }
    if (Get-ChildItem -LiteralPath $tools -Filter '*.tmp') { throw 'Incomplete extraction.' }
    & $install
    Assert-Executable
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
        if (-not $first.Contains("Data: $profileDir\data")) { throw 'Unexpected data location.' }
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
    Assert-Executable
    if (Test-Path -LiteralPath (Join-Path $work 'Scrolls')) { throw 'Touched the ZIP profile.' }
    & $uninstall
    Write-Output 'PASS'
} finally {
    Pop-Location
    foreach ($name in $previous.Keys) {
        if ($null -eq $previous[$name]) {
            if (Test-Path -LiteralPath "Env:$name") { Remove-Item -LiteralPath "Env:$name" }
        } else {
            [Environment]::SetEnvironmentVariable($name, $previous[$name])
        }
    }
}
