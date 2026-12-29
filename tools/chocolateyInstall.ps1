$ErrorActionPreference = 'Stop'
$arch = $env:PROCESSOR_ARCHITECTURE
if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
if ($arch -ne 'AMD64') { throw 'Scrolls requires Windows x64.' }

& (Join-Path $PSScriptRoot 'chocolateyBeforeModify.ps1')
function Get-ScrollsSHA256([IO.Stream]$Stream) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($hash.ComputeHash($Stream)).Replace('-', '')
    } finally { $hash.Dispose() }
}

function Get-ScrollsFileSHA256([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    try { return Get-ScrollsSHA256 $stream } finally { $stream.Dispose() }
}

$zip = Join-Path $PSScriptRoot 'scrolls-v0.1.0-windows-amd64.zip'
$zipHash = '02823c5f43836696308260b1bc402ca14e1f812ec0138a890cf6291f649af75a'
$exeHash = '208a5fa2c04fa9c0714c9494b6337fde790bb1ad3c2f4792fd583e6cfa84cf24'
$dir = Join-Path $PSScriptRoot 'server'
if (([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    throw 'Refusing redirected server directory.'
}
$target = Join-Path $dir 'scrolls.exe'
$launcher = Join-Path $PSScriptRoot 'scrolls.exe'
if ((Get-ScrollsFileSHA256 $launcher) -ne '@launcherHash@') {
    throw 'Scrolls launcher checksum mismatch.'
}

# Keep the verified file open without share-write or share-delete until extraction ends.
Add-Type -AssemblyName System.IO.Compression
$file = [IO.File]::OpenRead($zip)
try {
    if ((Get-ScrollsSHA256 $file) -ne $zipHash) {
        throw 'Scrolls ZIP checksum mismatch.'
    }
    $file.Position = 0
    $archive = [IO.Compression.ZipArchive]::new($file, [IO.Compression.ZipArchiveMode]::Read)
    try {
        # Extract only the signed release executable to a new file on the same volume.
        $entry = $archive.GetEntry('scrolls.exe')
        if ($null -eq $entry -or $entry.Length -ne 19150848) { throw 'Unexpected Scrolls ZIP contents.' }
        $temp = Join-Path $dir ([IO.Path]::GetRandomFileName() + '.tmp')
        $output = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
        try {
            try {
                $reader = $entry.Open()
                try { $reader.CopyTo($output) } finally { $reader.Dispose() }
                $output.Flush($true)
            } finally { $output.Dispose() }
            if ((Get-ScrollsFileSHA256 $temp) -ne $exeHash) {
                throw 'Scrolls executable checksum mismatch.'
            }
            if ([IO.File]::Exists($target)) {
                [IO.File]::Replace($temp, $target, [NullString]::Value)
            } else {
                [IO.File]::Move($temp, $target)
            }
        } finally {
            if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
        }
    } finally { $archive.Dispose() }
} finally { $file.Dispose() }
Write-Host 'Use scrolls start from a regular terminal. Run scrolls stop before upgrading or removing Scrolls.'
