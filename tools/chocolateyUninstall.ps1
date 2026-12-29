$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'chocolateyBeforeModify.ps1')
# Chocolatey owns the package files and their automatic shim.
# Never inspect or remove any user's profile.
