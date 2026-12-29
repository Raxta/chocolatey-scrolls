param([Parameter(Mandatory)][string]$Checkout)
$ErrorActionPreference = 'Stop'

# Both releasecheck and the launcher build run code from the application checkout.
$revision = git -C $Checkout rev-parse --verify HEAD
if ($LASTEXITCODE -ne 0 -or $revision -cne '8a2d5f20b5a1abb975fbfcf2a50423a468ed8a53') {
    throw 'Checkout must point to the Scrolls v0.1.0 release commit.'
}
$prefix = git -C $Checkout rev-parse --show-prefix
if ($LASTEXITCODE -ne 0 -or $prefix) { throw 'Use the root of the Scrolls checkout.' }
$changes = git -C $Checkout status --porcelain --untracked-files=all --ignored
if ($LASTEXITCODE -ne 0 -or $changes) {
    throw 'Use a clean Scrolls checkout. Keep downloads and build output outside it.'
}
return $revision
