# Builds the release assets in dist\:  powershell -ExecutionPolicy Bypass -File tools\release.ps1
# Attach ALL of them to the GitHub release. The hashes are of the exact bytes in dist\ (CRLF):
# never generate them from git blobs, which have LF, or from another copy.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$dist = Join-Path $root 'dist'
if (git -C $root status --porcelain) { throw 'Uncommitted changes: commit first, so the assets match the tag.' }
New-Item -ItemType Directory -Path $dist -Force | Out-Null
$sums = foreach ($f in 'NetTune.ps1', 'NetTune.cmd') {
    $bytes = [IO.File]::ReadAllBytes((Join-Path $root $f))
    if ([regex]::IsMatch([Text.Encoding]::UTF8.GetString($bytes), '(?<!\r)\n')) { throw "$f does not have CRLF line endings." }
    [IO.File]::WriteAllBytes((Join-Path $dist $f), $bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    '{0}  {1}' -f [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLower(), $f
}
[IO.File]::WriteAllText((Join-Path $dist 'SHA256SUMS.txt'), ($sums -join "`n") + "`n")
Compress-Archive -Path "$dist\NetTune.ps1", "$dist\NetTune.cmd" -DestinationPath "$dist\NetTune.zip" -Force
$sums
