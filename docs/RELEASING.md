# Releasing Gantt-It

A release is a git tag. Pushing a tag `v<major>.<minor>.<patch>` (optionally
with a pre-release suffix, `v1.0.0-rc.1`) builds that commit and publishes a
GitHub Release with the installer attached. Nothing is bumped by hand: no
version lives in a file that has to be edited before a release.

## Cut a release

1. Make sure `main` is green and holds what should ship.
2. Tag the `main` commit and push the tag:

   ```sh
   git fetch origin
   git tag -a v1.0.0 origin/main -m "Gantt-It 1.0.0"
   git push origin v1.0.0
   ```

3. Watch **Actions › release**. When it finishes, the release is at
   `https://github.com/jedbjorn/gantt-it/releases/tag/v1.0.0`.

A tag with a hyphen (`v1.0.0-rc.1`, `v1.1.0-beta.2`) is published as a
**pre-release**; it does not become "latest". Tags that are not
`v<a>.<b>.<c>[-<suffix>]` fail the workflow before anything is built, and so
does a tag on a commit that is not on `main`.

## What the workflow does

`.github/workflows/release.yml`, on a pushed `v*` tag:

1. **Resolve version.** `v1.0.0-rc.1` → version `1.0.0-rc.1`. The MSI's
   ProductVersion is the numeric part, `1.0.0` (Windows Installer only accepts
   numbers; major and minor at most 255, patch at most 65535). Fails unless
   the tagged commit is reachable from `origin/main`.
2. **Build.** Runs the same reusable pipeline as every PR (`_build.yml`)
   against the tagged commit, with `-p:GanttItVersion=<version>`:
   - Core tests (net8.0 and net10.0) and the six configuration builds.
   - On Windows: `Release R25`, `Release R26` and `Release R27`, staged with
     `installer/stage.sh`, packed into one per-user MSI, and checked by
     `installer/inspect-msi.ps1`: UpgradeCode, per-user scope, file name and
     ProductVersion against the tag, the exact file set for each Revit year
     (against the staged folders too), folder cleanup on uninstall, the
     Revit detection wiring (per-year component conditions, AppSearch,
     launch condition), and each year's `GanttIt.Revit.dll` ProductVersion
     (the AppVersion it stamps) equal to the tag version.
   - Signing (a pushed tag only, see [Code signing](#code-signing)): every
     staged `GanttIt*.dll` is signed before WiX packs it, then the MSI, and
     `installer/verify-signatures.ps1` checks the MSI, every DLL inside it
     and every DLL in the three zips.
3. **Release.** The read-only `assets` job collects and checksums the assets;
   then `publish`, the only job with write access, creates the GitHub Release
   for the tag with auto-generated notes and these assets:
   - `GanttIt-<version>.exe` — the recommended setup, containing the signed MSI.
   - `GanttIt-<version>.msi` — the installer (Revit 2025, 2026 and 2027;
     it installs for the years it finds).
   - `GanttIt-<version>-Revit2025.zip`, `GanttIt-<version>-Revit2026.zip`,
     `GanttIt-<version>-Revit2027.zip` — the contents of `Addins\<year>\`
     for a manual install.
   - `SHA256SUMS.txt` — over the files as published (signed).

If any job fails, no release is created. Fix the problem on `main`, delete the
tag (`git push origin :refs/tags/v1.0.0` and `git tag -d v1.0.0`), and tag
again; or tag the next version instead.

## Where the version goes

`GanttItVersion` is the one MSBuild property that carries the tag
(`Directory.Build.props`). From it:

| Consumer | Release build `v1.0.0-rc.1` | Push/PR or local build |
|---|---|---|
| Assembly `InformationalVersion` | `1.0.0-rc.1` | `0.0.0-dev+<commit>` |
| `AppVersion` stored with every chart | `1.0.0-rc.1` | `0.0.0-dev+<commit>` |
| `AssemblyVersion` / `FileVersion` | `1.0.0.0` | `0.0.0.0` |
| MSI ProductVersion | `1.0.0` | `0.0.0` |
| MSI file name | `GanttIt-1.0.0-rc.1.msi` | `GanttIt-0.0.0-dev.msi` |

The MSI's UpgradeCode (`644FCAD5-E631-4441-9A11-75F175565136`, in
`installer/Product.wxs`) is fixed forever: it is how Windows recognises a new
MSI as an upgrade of the installed one. A newer MSI replaces the installed
version in place (one entry in Settings › Apps); an older one refuses to
install over a newer one. An MSI with the *same* ProductVersion also replaces
it, so `1.0.0` installs cleanly over `1.0.0-rc.1`.

The flip side: an rc and its final share one ProductVersion (`1.0.0-rc.1`
and `1.0.0` are both `1.0.0` to Windows), so **an rc MSI silently replaces an
installed final of the same a.b.c**, with no downgrade warning, and Settings ›
Apps shows the same version, `1.0.0`, for either. To tell which build is
installed, check the Product version of
`%AppData%\Autodesk\Revit\Addins\<year>\GanttIt\GanttIt.Revit.dll` (file
Properties › Details), or the `AppVersion` a newly saved chart records. Don't
hand rc MSIs to users once the final is out.

## Rehearse without publishing

**Actions › release › Run workflow** asks for a version (for example
`1.0.0-rc.1`) and runs the resolve, build and assets jobs exactly as a tag
would, then skips `publish`: the assets job prints the release it *would*
create, nothing is published, and no job gets write access. Run it from
`main`; on another branch the "on main" check only warns. Its artifacts (`GanttIt-msi`, `GanttIt-zips`) carry the chosen
version, which also makes it the way to get test MSIs with distinct versions:

```sh
gh workflow run release.yml -f version=1.0.0-rc.1
gh run download <run-id> -n GanttIt-msi
```

Every PR and push to `main` also uploads a `GanttIt-msi` artifact, with the
dev version `0.0.0-dev`.

## Verify a release

1. The release page lists the EXE, the MSI, the three zips and `SHA256SUMS.txt`, and is
   marked pre-release exactly when the tag has a suffix.
2. The **Verify signatures** step of the release run's MSI job passed and
   listed the EXE, MSI and each `GanttIt*.dll` of the MSI and the zips as `Valid`,
   signer `AnJ Arch-Tech LLC`, with a timestamp. On Windows, the downloaded
   MSI's **Properties › Digital Signatures** shows AnJ Arch-Tech LLC and a
   timestamp (see [Code signing](#code-signing) for a PowerShell check).
3. The **Inspect MSI** step of the release run's MSI job passed and printed
   `ProductVersion` equal to the tag's numeric part, the `Addins\2025\`,
   `Addins\2026\` and `Addins\2027\` file lists, the Revit detection, and
   each year's `GanttIt.Revit.dll` ProductVersion equal to the tag version.
4. On a Windows machine with Revit: install the EXE (no admin prompt), confirm
   Settings › Apps shows **Gantt-It** with the new version and that only the
   `Addins\<year>\GanttIt\` folders of the installed Revit years were
   created, start one of them (choose **Always Load** if Revit asks), and
   open the Gantt-It panel. Generate or reopen a chart; its stored `AppVersion` is the release
   version.

## Build the MSI locally (Windows)

Needs the .NET 8 and .NET 10 SDKs; WiX comes from NuGet. From the repo root,
in Git Bash:

```sh
export GANTTIT_VERSION=1.0.0
for r in R25 R26 R27; do
  dotnet build src/GanttIt.Revit/GanttIt.Revit.csproj -c "Release $r" -p:GanttItVersion=1.0.0
done
for year in 2025 2026 2027; do bash installer/stage.sh $year; done
dotnet build installer/GanttIt.Installer.wixproj -c Release -p:GanttItVersion=1.0.0
powershell -File installer/inspect-msi.ps1 -Msi installer/bin/Release/GanttIt-1.0.0.msi -Version 1.0.0 -Stage installer/stage
powershell -File installer/smart/Build-Setup.ps1 -Msi installer/bin/Release/GanttIt-1.0.0.msi -Output installer/bin/Release/GanttIt-1.0.0.exe -Icon installer/branding/ganttit.ico
```

Unset `GANTTIT_VERSION` and omit `-p:GanttItVersion` for a dev build (`GanttIt-0.0.0-dev.msi`). The setup
artwork in `installer/branding/` is generated by
`tools/make_installer_branding.py`.

A local build is unsigned; only a tag release is signed.

## Code signing

Releases after v1.1.1 are Authenticode-signed by **AnJ Arch-Tech LLC**, the
legal name behind Designs/OS, through Azure Artifact Signing (Public Trust).
On a pushed `v*` tag only, `_build.yml`'s MSI job (input `sign`, environment
`signing`, OIDC login, no stored secret) signs:

- every `GanttIt*.dll` of the three staged Revit years (`GanttIt.Revit.dll`,
  `GanttIt.Core.dll` and the `fr`/`es`/`de` satellite assemblies), before WiX
  packs them, so the MSI and the manual-install zips carry the same signed
  files;
- then `GanttIt-<version>.msi` followed by the wrapper `GanttIt-<version>.exe`.

Each signature uses SHA-256, an RFC 3161 timestamp from
`http://timestamp.acs.microsoft.com` (the certificates are short-lived and
renew themselves; the timestamp keeps a signature valid after its certificate
expires) and the description "Designs/OS Gantt-It". The MSI's Manufacturer and
the assemblies' Company are Designs/OS. `installer/verify-signatures.ps1`
then fails the run, before anything is uploaded or published, unless the EXE, the MSI
and each DLL inside it and in the zips is `Valid`, signed by AnJ Arch-Tech LLC
and timestamped, and every DLL is Gantt-It's own.

PR and push builds, local builds and release dry runs (**Run workflow**) are
never signed: the `signing` environment admits `v*` tags only and nothing
else names it. The same script checks those builds carry no signature.

To check a download on Windows: file **Properties › Digital Signatures**
(signer AnJ Arch-Tech LLC, with a timestamp), or in PowerShell:

```powershell
Get-AuthenticodeSignature .\GanttIt-1.2.0.msi |
  Format-List Status, @{n='Signer';e={$_.SignerCertificate.Subject}}, @{n='Timestamp';e={$_.TimeStamperCertificate.Subject}}
```

`Status` must be `Valid` and the signer `CN=AnJ Arch-Tech LLC, O=AnJ
Arch-Tech LLC, …`. The same works on `GanttIt.Revit.dll` of an installed
`Addins\<year>\GanttIt\` folder or an unzipped manual install.
