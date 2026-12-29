# Scrolls for Chocolatey

[Русский](README.ru.md) · [Package specification](scrolls.nuspec) · [Verification](VERIFICATION.txt)

This repository contains the Windows x64 packaging files for [Scrolls v0.1.0](https://github.com/Raxta/scrolls/releases/tag/v0.1.0). You can build and test the package locally. It is not yet available in the Chocolatey Community Repository.

## Build a local package

Use Git, PowerShell, Go 1.27.4, GitHub CLI with access to public attestations, and Chocolatey CLI. Start in the directory that contains `scrolls.nuspec`. Review the scripts and [verify the public key independently](https://github.com/Raxta/scrolls/blob/v0.1.0/docs/release.md).

These commands create a fresh workspace and download the application source and four release files. Keep the source checkout clean. Stop on any error.

```powershell
$ErrorActionPreference = 'Stop'
$work = (New-Item -ItemType Directory -Path (Join-Path $PWD "bin\build-$([guid]::NewGuid())")).FullName
$checkout = Join-Path $work 'scrolls'
$release = Join-Path $work 'release'
$out = Join-Path $work 'package'
git -c core.autocrlf=false clone --depth 1 --branch v0.1.0 https://github.com/Raxta/scrolls.git $checkout
if ($LASTEXITCODE -ne 0) { throw 'Clone failed' }
gh release download v0.1.0 --repo Raxta/scrolls --dir $release -p scrolls-v0.1.0-windows-amd64.zip -p manifest.json -p manifest.json.sig -p SHA256SUMS
if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
& .\build.ps1 -Checkout $checkout -ReleaseDir $release -OutputDir $out
$feed = (New-Item -Type Directory -Path "$out\feed").FullName
Push-Location "$out\stage"
try { choco pack scrolls.nuspec --output-directory $feed } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed' }
Get-FileHash "$feed\scrolls.0.1.0.nupkg" -Algorithm SHA256
```

The build checks GitHub attestations against the workflow, commit and tag. It verifies the owner's ML-DSA-65 signature on the manifest, the checksums and the ZIP contents. It also checks the launcher against a build from [the public commit](https://github.com/Raxta/scrolls/commit/8a2d5f20b5a1abb975fbfcf2a50423a468ed8a53). The package includes launcher source, rebuild instructions, the MIT license and third-party notices. The release signature covers the ZIP. The launcher and the nupkg have separate checksums.

The package adds a launcher because the ZIP's managed commands expect private copies of the application. The launcher reuses Scrolls profile checks and authenticated process control. It runs the portable `serve` command in the original release executable and sends a console break to its own process group on stop.

## Test and install

Use a disposable Windows x64 environment with an independent Chocolatey installation. Keep operating system protections enabled. Check for an existing `scrolls` command or package first. Do not use a production prefix for negative tests. The following test runs scripts in a private copy of the staged package. It uses a temporary user profile. The expected failure on an occupied port writes a startup error to stderr.

```powershell
& .\test.ps1 -Checkout $checkout -Stage "$out\stage" -WorkDir "$out\check" -CheckStopRetry
```

Review the nupkg and its `tools\VERIFICATION.txt` before installing. Use the absolute path to the local feed as `$feed`. Install through Chocolatey. If the installation needs an administrator, return to a regular terminal before starting the application.

```powershell
choco install scrolls --version=0.1.0 --source="$feed"
Get-Command scrolls
scrolls --version
scrolls start
scrolls status
```

The command should resolve to `$env:ChocolateyInstall\bin\scrolls.exe`. Chocolatey installs the launcher under `lib\scrolls\tools`. It verifies the pinned SHA-256 before reading ZIP entries. Only the server in `tools\server` runs Scrolls. Installation does not start the server or create a user profile.

At first start, enter two different random tokens at the hidden prompts. The private profile stores them in plaintext. Use loopback only. Anyone with access to the HTTP port can read data. If necessary, select another port with `scrolls start --listen 127.0.0.1:18081`. Use the URL from `status` and continue at step 2 of the [first run guide](https://github.com/Raxta/scrolls/blob/v0.1.0/docs/first-run.md).

## Upgrade, remove and recover

Use `scrolls stop` for every user. Check `scrolls status` for the stopped state (exit code 3). Back up the entire `%LOCALAPPDATA%\Scrolls-Chocolatey` profile, including hidden files, to private storage and verify the copy. The separate ZIP profile in `%LOCALAPPDATA%\Scrolls` stays intact. Do not share a data directory between servers.

When a newer package is available, use `choco upgrade scrolls --source="$feed"`. Start Scrolls from a regular terminal again. To remove the package, stop and back up as above, then run `choco uninstall scrolls`. Chocolatey keeps the user profile. Reinstalling the package reuses it. The launcher rejects `scrolls install`, `update`, `rollback` and `uninstall`.

If the checksum fails, stop and obtain a verified package. If files are busy, stop all instances before retrying. After interruption, inspect `choco list --exact scrolls`, the command path and the installed version. Preserve the user profile and logs. Never delete a profile to repair a package.

If the first `scrolls stop` times out, inspect the server log and run `scrolls status`. If the supervisor failed to send the shutdown signal and the state is still `running`, retry `scrolls stop`. The optional test switch above rebuilds a test launcher and simulates one such failure.

An interrupted extraction can leave a `.tmp` file in `tools\server` until package cleanup. Do not run or rename this file.

- When the server file exists, the script uses `File.Replace`. Interruption before that step leaves the previous executable intact.
- During `choco upgrade`, Chocolatey 2.8.0 removes the previous package before calling the install script. Interruption before `File.Move` can leave a version in `choco list` and a command shim with no server executable. A normal install can return success without repairing the package.

If the server or shim is missing, verify the launcher checksum against the trusted package. Run the stop command below for each affected user. Proceed only after all instances have stopped. Set `$version` to the exact intended package version from the verified local feed. Use `--force` only for this repair. After installation, check both the command path and the reported release.

```powershell
$launcher = Join-Path $env:ChocolateyInstall 'lib\scrolls\tools\scrolls.exe'
& $launcher stop
if ($LASTEXITCODE -ne 0) { throw 'Check the logs before reinstalling' }
choco install scrolls --force --version=$version --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Repair failed' }
Get-Command scrolls
scrolls --version
```

Copy the entire backed-up `data` directory to a separate private location to inspect it. The profile records the original directory identity. Replacing that directory will prevent startup. With the same version of Scrolls, run `scrolls validate --data-dir $copy` on the working copy. After validation, run `scrolls serve --data-dir $copy --listen 127.0.0.1:18080` with distinct temporary `SCROLLS_HARNESS_TOKEN` and `SCROLLS_AGENT_TOKEN` environment variables. The server may write to the working copy. Press Ctrl+C to stop it.

## Acceptance checks

In the isolated environment, repeat install and start, check status from another directory and confirm one listener and one data store. Test busy-file rejection, then stop twice. Verify that settings, tokens, data and backups survive a local package revision upgrade and uninstall. For the upgrade test, copy the stage and change only the nuspec version to `0.1.0.1` before packing it into the test feed. This checks package replacement with the same application version. Keep the test revision out of distribution.
