param([Parameter(Mandatory)][string]$Checkout)
$ErrorActionPreference = 'Stop'

# releasecheck runs code from the application checkout.
$revision = git -C $Checkout rev-parse --verify HEAD
if ($LASTEXITCODE -ne 0 -or $revision -cne 'd4aa474386369b092efeadd4990477bf0b562dff') {
    throw 'Checkout must point to the Scrolls v0.1.2 release commit.'
}
$prefix = git -C $Checkout rev-parse --show-prefix
if ($LASTEXITCODE -ne 0 -or $prefix) { throw 'Use the root of the Scrolls checkout.' }
$changes = git -C $Checkout status --porcelain --untracked-files=all --ignored
if ($LASTEXITCODE -ne 0 -or $changes) {
    throw 'Use a clean Scrolls checkout. Keep downloads and build output outside it.'
}
return $revision
