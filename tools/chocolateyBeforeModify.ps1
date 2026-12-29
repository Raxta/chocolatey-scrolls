$ErrorActionPreference = 'Stop'
# Chocolatey versions can treat a before-modify failure as a warning.
# Check again in both install and uninstall.
foreach ($relative in 'scrolls.exe', 'server\scrolls.exe') {
    $path = Join-Path $PSScriptRoot $relative
    if ([IO.File]::Exists($path)) {
        # Windows can keep the image mapped briefly after a clean stop.
        for ($attempt = 0; ; $attempt++) {
            try {
                $probe = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
                $probe.Dispose()
                break
            } catch {
                if ($attempt -ge 10) {
                    throw "Scrolls is busy or inaccessible. Run scrolls stop for every user and retry. File: $path"
                }
                [Threading.Thread]::Sleep(100)
            }
        }
    }
}
