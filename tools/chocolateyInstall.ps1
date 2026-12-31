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

$zip = Join-Path $PSScriptRoot 'scrolls-v0.1.2-windows-amd64.zip'
$zipHash = 'b2bf9ae513e2ff6cd965ee8c8f37aa97b1600202c1f126a9dddfa8e1180c92cb'
$exeHash = '48b760574e0049163cd233a11ba99b1e4205df7725c998ed6a3b734077868699'
$target = Join-Path $PSScriptRoot 'scrolls.exe'
$marker = Join-Path $PSScriptRoot 'scrolls.package'
if (([IO.File]::GetAttributes($marker) -band [IO.FileAttributes]::ReparsePoint) -or
    [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($marker)) -cne 'chocolatey') {
    throw 'Invalid Scrolls package marker.'
}
if ([IO.File]::Exists((Join-Path $PSScriptRoot 'server\scrolls.exe'))) {
    throw 'The previous Scrolls server is still installed. Check the Chocolatey upgrade log.'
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
        if ($null -eq $entry -or $entry.Length -ne 19167232) { throw 'Unexpected Scrolls ZIP contents.' }
        $temp = Join-Path $PSScriptRoot ([IO.Path]::GetRandomFileName() + '.tmp')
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
