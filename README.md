# Scrolls for Chocolatey

[Русский](README.ru.md) · [Package specification](scrolls.nuspec) · [Verification](VERIFICATION.txt)

This package installs the original Windows x64 executable from [Scrolls v0.1.2](https://github.com/Raxta/scrolls/releases/tag/v0.1.2). Scrolls supports Chocolatey directly. This version fixes a startup failure when the startup message is exactly 512 bytes. The package does not include the separate launcher from v0.1.0.

Chocolatey creates its standard command shim at `$env:ChocolateyInstall\bin\scrolls.exe`. It points to the only application executable, `lib\scrolls\tools\scrolls.exe`. The adjacent `scrolls.package` file selects Chocolatey mode. Keep this file with the executable.

## Build a local package

Use Git, PowerShell, Go 1.27 or later, GitHub CLI with access to public attestations, and Chocolatey CLI. Go runs the release verifier. The package uses the prebuilt release executable.

Start in the folder that contains `scrolls.nuspec`. Review the scripts and [verify the public key independently](https://github.com/Raxta/scrolls/blob/v0.1.2/docs/release.md). Keep the application checkout clean. Stop on any error.

```powershell
$ErrorActionPreference = 'Stop'
$work = (New-Item -ItemType Directory -Path (Join-Path $PWD "bin\build-$([guid]::NewGuid())")).FullName
$checkout = Join-Path $work 'scrolls'
$release = Join-Path $work 'release'
$out = Join-Path $work 'package'
git -c core.autocrlf=false clone --depth 1 --branch v0.1.2 https://github.com/Raxta/scrolls.git $checkout
if ($LASTEXITCODE -ne 0) { throw 'Clone failed' }
gh release download v0.1.2 --repo Raxta/scrolls --dir $release -p scrolls-v0.1.2-windows-amd64.zip -p manifest.json -p manifest.json.sig -p SHA256SUMS
if ($LASTEXITCODE -ne 0) { throw 'Download failed' }
& .\build.ps1 -Checkout $checkout -ReleaseDir $release -OutputDir $out
$feed = (New-Item -Type Directory -Path "$out\feed").FullName
Push-Location "$out\stage"
try { choco pack scrolls.nuspec --output-directory $feed } finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed' }
Get-FileHash "$feed\scrolls.0.1.2.nupkg" -Algorithm SHA256 | Format-List
```

The build checks GitHub attestations against the workflow, commit and tag. It verifies the owner's ML-DSA-65 signature on the manifest, the checksums and the ZIP contents. The signed manifest covers the release ZIP. Check the package and scripts separately. The package includes the MIT license and third-party notices.

## Test and install

Use a disposable Windows x64 environment with an independent Chocolatey installation. Keep OS protections enabled. Check for an existing `scrolls` command or package first. The test uses a private copy of the staged tools and a temporary profile. It checks tampering, interrupted extraction, package commands, an occupied port, repeated starts and stops, and busy files. Expect a final `PASS`.

```powershell
& .\test.ps1 -Stage "$out\stage" -WorkDir "$out\check"
```

Inspect the nupkg and follow [VERIFICATION.txt](VERIFICATION.txt). Use the absolute path of the trusted local feed as `$feed`.

```powershell
choco install scrolls --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Install failed' }
```

Installation verifies the embedded ZIP before extraction and the executable before moving it into place. It leaves profiles and services untouched. Open a regular terminal. Confirm that the command resolves to the Chocolatey shim and that the version is v0.1.2 at [d4aa474](https://github.com/Raxta/scrolls/commit/d4aa474386369b092efeadd4990477bf0b562dff) before starting Scrolls.

```powershell
Get-Command scrolls
scrolls --version
scrolls start
scrolls status
```

At first start, enter two different random tokens at the hidden prompts. The private profile stores them in plaintext. Use loopback only. Anyone with access to the HTTP port can read data. If necessary, select another port with `scrolls start --listen 127.0.0.1:18081`. Use the URL from `status` and continue at step 2 of the [first run guide](https://github.com/Raxta/scrolls/blob/v0.1.2/docs/first-run.md).

## Upgrade or remove

Each user must run `scrolls stop` and confirm the stopped state with `scrolls status` (exit code 3). Back up each entire `%LOCALAPPDATA%\Scrolls-Chocolatey` profile, including hidden files, to private storage. Check each backup before you continue. The ZIP profile in `%LOCALAPPDATA%\Scrolls` is separate. Do not share a data directory between servers.

If a local build of 0.1.1 shows `State: failed or unknown` after `scrolls stop`, confirm that the server exited and that its log shows `managed startup was not acknowledged` for that attempt. Only then retry once on loopback with a different number of digits in the port. For example, switch from port 8080 to `scrolls start --listen 127.0.0.1:0`. Run `scrolls stop` and confirm `State: stopped` with `scrolls status`. If the cause is unclear or the retry fails, stop and preserve the profile.

To upgrade from 0.1.0 or a local build of 0.1.1, run the following command with the verified local feed.

```powershell
choco upgrade scrolls --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Upgrade failed' }
```

Check the version and start Scrolls again from a regular terminal. The program reuses the existing Chocolatey profile. For removal, stop and back up as above, then run `choco uninstall scrolls`. Reinstalling the package reuses the retained profile. Use Chocolatey for package changes. Scrolls redirects users of `install`, `update`, `rollback` and `uninstall` to Chocolatey.

## Recover from an interruption

If a checksum fails, stop and obtain a verified package. If files are busy, stop all instances before retrying. After an interruption, preserve the profiles and logs. Check `choco list --exact scrolls`, the shim, the installed executable and its marker. Do not run an incomplete installation or rename temporary files.

Chocolatey can remove the old package before the new executable is in place. The package list alone cannot confirm success. If a normal install leaves files missing, verify the local package again and confirm that all users have stopped Scrolls. Use `--force` only for this repair.

```powershell
choco install scrolls --force --version=0.1.2 --source="$feed"
if ($LASTEXITCODE -ne 0) { throw 'Repair failed' }
Get-Command scrolls
scrolls --version
```

To inspect a backup, copy the entire backed-up `data` directory to a separate private location. Replacing the original directory changes its identity and prevents startup. Use the version that wrote the data. Run `scrolls validate --data-dir $copy` on the working copy. After validation, run `scrolls serve --data-dir $copy --listen 127.0.0.1:18080` with distinct temporary `SCROLLS_HARNESS_TOKEN` and `SCROLLS_AGENT_TOKEN` environment variables. The server may write to the working copy. Press Ctrl+C to stop it.
