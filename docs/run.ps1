# NetTune bootstrap:  irm https://dmparede.github.io/NetTune/run.ps1 | iex
# Downloads the latest release to %ProgramFiles%\NetTune, checks its SHA256 and opens NetTune.
# Keep this file ASCII without BOM, and without "exit": it runs inside the caller's session.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'   # the progress bar makes downloads crawl in 5.1
    $self = 'https://dmparede.github.io/NetTune/run.ps1'
    $base = 'https://github.com/dmparede/NetTune/releases/latest/download'
    # Only administrators can write there, and NetTune runs elevated from it. Read from the registry and not
    # from a variable: same folder in 32 and 64 bits, and a user variable cannot redirect it.
    $pf = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion').ProgramW6432Dir
    if (-not $pf) { $pf = [Environment]::GetFolderPath('ProgramFiles') }
    $dir = Join-Path $pf 'NetTune'
    $ps = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $files = 'NetTune.ps1', 'NetTune.cmd'
    $tmp = $null
    $admin = $false

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $admin = $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $admin) {
            Write-Host '  NetTune: asking for administrator rights...'
            try {
                Start-Process $ps -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -Command "irm ' + $self + ' | iex"')
                return
            } catch {
                # Nothing can be installed, but a copy that is already there and up to date can run.
                Write-Host '  Not granted: only an installed, up to date copy can run.' -ForegroundColor Yellow
            }
        }

        # Read in memory. The server may send it as octet-stream, then Content is a byte array.
        try { $sums = (Invoke-WebRequest "$base/SHA256SUMS.txt" -UseBasicParsing).Content }
        catch { throw "Could not download SHA256SUMS.txt from the latest release: $($_.Exception.Message)" }
        if ($sums -is [byte[]]) { $sums = [Text.Encoding]::ASCII.GetString($sums) }

        $want = @{}
        foreach ($line in ($sums -split "`r?`n")) {
            if ($line -match '^([0-9a-fA-F]{64})\s+\*?(\S+)\s*$') { $want[$Matches[2]] = $Matches[1].ToUpper() }
        }
        foreach ($f in $files) { if (-not $want[$f]) { throw "SHA256SUMS.txt has no hash for $f." } }

        # .NET instead of Get-FileHash: that cmdlet can be missing when 5.1 is started from PowerShell 7.
        $hash = {
            param($path)
            $sha = [Security.Cryptography.SHA256]::Create()
            try { [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($path))).Replace('-', '') }
            finally { $sha.Dispose() }
        }

        # Same hash as the latest release = same version: not downloaded again.
        $need = @($files | Where-Object {
            $p = Join-Path $dir $_
            -not (Test-Path -LiteralPath $p) -or (& $hash $p) -ne $want[$_]
        })
        if ($need.Count -eq 0) {
            Write-Host "  NetTune is up to date in $dir"
        } elseif (-not $admin) {
            throw "Installing or updating NetTune in $dir needs administrator rights.`n  Run the command again and accept, or download NetTune.zip: https://github.com/dmparede/NetTune/releases/latest"
        } else {
            # Downloaded and checked inside the protected folder: in %TEMP% another program could change a
            # file after the check. Nothing is put in place until every SHA256 matches.
            $tmp = Join-Path $dir ('download-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tmp -Force | Out-Null
            foreach ($f in $need) {
                Write-Host "  Downloading $f..."
                $p = Join-Path $tmp $f
                Invoke-WebRequest "$base/$f" -OutFile $p -UseBasicParsing
                $got = & $hash $p
                if ($got -ne $want[$f]) {
                    throw ("The SHA256 of $f does not match the release, so nothing was installed or run.`n" +
                           "    expected: $($want[$f])`n    got:      $got`n" +
                           "  The download may be damaged or changed on the way. Try again; if it repeats, open an issue:`n" +
                           "  https://github.com/dmparede/NetTune/issues")
                }
            }
            foreach ($f in $need) { Move-Item -LiteralPath (Join-Path $tmp $f) -Destination (Join-Path $dir $f) -Force }
            Write-Host "  SHA256 checked. NetTune is in $dir" -ForegroundColor Green
        }

        # The window; if it cannot open, the menu. The handle is read now or ExitCode would be empty.
        Write-Host '  Opening the window...'
        $p = Start-Process $ps -WindowStyle Hidden -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $dir 'NetTune.ps1') + '" -Gui')
        [void]$p.Handle
        $p.WaitForExit()
        if ($p.ExitCode -eq 0) { return }
        Write-Host "  The window failed (code $($p.ExitCode)): opening the menu." -ForegroundColor Yellow

        # /elevated: the UAC question was already asked above.
        & (Join-Path $dir 'NetTune.cmd') /elevated
    } catch {
        Write-Host ''
        Write-Host "  NetTune: $($_.Exception.Message)" -ForegroundColor Red
        # The elevated window closes by itself: leave time to read.
        if ($admin) { try { [void](Read-Host '  Press Enter to close') } catch { } }
    } finally {
        if ($tmp -and (Test-Path -LiteralPath $tmp)) {
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            if (-not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir -ErrorAction SilentlyContinue }
        }
    }
}
