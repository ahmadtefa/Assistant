<#
Packages the Windows builds into one ZIP per app, with the Visual C++ runtime
inside so the app starts on a machine that never had the redistributable.

Flutter's Windows release build links against msvcp140.dll, vcruntime140.dll and
vcruntime140_1.dll but does not copy them. A clean Windows machine then fails
at start-up with "VCRUNTIME140.dll was not found".

The runtime is copied from the Visual Studio redistributable that built the app,
never from System32, and every binary's imports are checked before the ZIP is
written. A debug runtime (msvcp140d.dll and friends) in the build output fails
the run: a release build must not need one.
#>

[CmdletBinding()]
param(
    [string]$DistRoot = 'dist'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$apps = @(
    @{ Folder = 'secretary'; Exe = 'Kayan-Secretary.exe'; Zip = 'Kayan-Secretary-Windows.zip' },
    @{ Folder = 'manager';   Exe = 'Kayan-Manager.exe';   Zip = 'Kayan-Manager-Windows.zip' }
)

$required = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$alsoCopy = @('concrt140.dll', 'msvcp140_1.dll', 'msvcp140_2.dll',
              'msvcp140_atomic_wait.dll', 'msvcp140_codecvt_ids.dll')

# A debug build of the C++ runtime, e.g. msvcp140d.dll. Never ships.
$debugPattern = '^(msvcp|vcruntime|concrt|vcamp|vccorlib|vcomp)[0-9]*(_[a-z0-9]+)*d\.dll$'

# Needed by dartjni.dll, which loads the JVM only when Java interop is used.
# This app has no Java interop, so the JVM is not bundled.
$allowedMissing = @('jvm.dll')

# api-ms-win-*.dll are API sets, not files a program ships: Windows resolves
# them through its own loader, and Windows 10 and later always have them. The
# Universal CRT that the runtime needs is one of them.
$windowsApiSet = '^api-ms-win-'

function Find-CrtFolder {
    $roots = @()
    if ($env:ProgramFiles) { $roots += $env:ProgramFiles }
    if (${env:ProgramFiles(x86)}) { $roots += ${env:ProgramFiles(x86)} }
    $found = @()
    foreach ($root in $roots) {
        $pattern = Join-Path $root 'Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT'
        $found += @(Get-ChildItem -Path $pattern -Directory -ErrorAction SilentlyContinue)
    }
    if ($found.Count -eq 0) {
        throw 'No Visual C++ redistributable CRT folder found under Microsoft Visual Studio. The runner image changed; fix this step instead of shipping without the runtime.'
    }
    return $found | Sort-Object {
        $version = Split-Path (Split-Path $_.FullName -Parent) -Leaf
        try { [version]$version } catch { [version]'0.0.0' }
    } -Descending | Select-Object -First 1
}

function Find-Dumpbin {
    $roots = @()
    if ($env:ProgramFiles) { $roots += $env:ProgramFiles }
    if (${env:ProgramFiles(x86)}) { $roots += ${env:ProgramFiles(x86)} }
    $found = @()
    foreach ($root in $roots) {
        $pattern = Join-Path $root 'Microsoft Visual Studio\*\*\VC\Tools\MSVC\*\bin\Hostx64\x64\dumpbin.exe'
        $found += @(Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue)
    }
    if ($found.Count -eq 0) {
        throw 'dumpbin.exe not found under Microsoft Visual Studio, so the dependency check cannot run.'
    }
    return $found | Sort-Object FullName -Descending | Select-Object -First 1
}

function Get-Dependencies {
    param([string]$Path, [string]$Dumpbin)
    $output = & $Dumpbin /nologo /dependents $Path 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "dumpbin failed on $Path`n$($output -join "`n")"
    }
    $names = @()
    foreach ($line in $output) {
        if ($line -match '^\s+([A-Za-z0-9_.\-]+\.dll)\s*$') { $names += $Matches[1].ToLower() }
    }
    return $names
}

$crt = Find-CrtFolder
Write-Host "Visual C++ runtime source: $($crt.FullName)"
foreach ($name in $required) {
    if (-not (Test-Path (Join-Path $crt.FullName $name))) {
        throw "The redistributable CRT folder has no ${name}: $($crt.FullName)"
    }
}

$dumpbin = Find-Dumpbin
Write-Host "dumpbin: $($dumpbin.FullName)"

try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop } catch { }

foreach ($app in $apps) {
    $folder = Join-Path $DistRoot $app.Folder
    if (-not (Test-Path $folder)) { throw "Build folder missing: $folder" }

    # 1. Nothing built against the debug runtime may ship.
    $debugFiles = @(Get-ChildItem $folder -File | Where-Object { $_.Name.ToLower() -match $debugPattern })
    if ($debugFiles.Count -gt 0) {
        $names = ($debugFiles | ForEach-Object { $_.Name }) -join ', '
        throw "$folder contains the debug Visual C++ runtime ($names). A release build must not depend on it; find what pulled it in instead of shipping it."
    }

    # 2. Put the runtime beside the exe.
    foreach ($name in $required) {
        Copy-Item (Join-Path $crt.FullName $name) (Join-Path $folder $name) -Force
    }
    foreach ($name in $alsoCopy) {
        $source = Join-Path $crt.FullName $name
        if (Test-Path $source) { Copy-Item $source (Join-Path $folder $name) -Force }
    }

    # 3. Everything a binary needs is either beside it or part of Windows.
    $bundled = @(Get-ChildItem $folder -File | ForEach-Object { $_.Name.ToLower() })
    $problems = @()
    foreach ($binary in @(Get-ChildItem $folder -Recurse -File | Where-Object { $_.Extension -in @('.exe', '.dll') })) {
        $deps = Get-Dependencies -Path $binary.FullName -Dumpbin $dumpbin.FullName
        $external = @($deps | Where-Object {
            ($bundled -notcontains $_) -and
            ($allowedMissing -notcontains $_) -and
            ($_ -notmatch $windowsApiSet) -and
            (-not (Test-Path (Join-Path $env:SystemRoot "System32\$_")))
        })
        if ($external.Count -gt 0) { $problems += "$($binary.Name) needs $($external -join ', ')" }
        Write-Host ("  {0,-38} {1} dependencies" -f $binary.Name, $deps.Count)
    }
    if ($problems.Count -gt 0) {
        throw "$folder has dependencies that are neither bundled nor part of Windows:`n  $($problems -join "`n  ")"
    }

    # 4. One ZIP per app, contents at the root like a folder the user can copy.
    $zip = Join-Path $DistRoot $app.Zip
    if (Test-Path $zip) { Remove-Item $zip -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        (Resolve-Path $folder).Path,
        (Join-Path (Resolve-Path $DistRoot).Path $app.Zip),
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false)

    # 5. Read the ZIP back: the exe, the data and the runtime must all be inside.
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try { $entries = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') }) }
    finally { $archive.Dispose() }

    # Every file in the folder must be inside the ZIP. A file left out is a
    # program that will not start on someone else's machine.
    $base = (Resolve-Path $folder).Path
    $onDisk = @(Get-ChildItem $folder -Recurse -File | ForEach-Object {
        [System.IO.Path]::GetRelativePath($base, $_.FullName).Replace([char]92, [char]47)
    })
    $leftOut = @($onDisk | Where-Object { $entries -notcontains $_ })
    if ($leftOut.Count -gt 0) {
        throw "$($app.Zip) left out $($leftOut.Count) file(s): $($leftOut -join ', ')"
    }

    $needed = @($app.Exe, 'data/app.so', 'data/icudtl.dat') + $required
    $missing = @($needed | Where-Object { $entries -notcontains $_ })
    if ($missing.Count -gt 0) {
        throw "$($app.Zip) is missing: $($missing -join ', ')"
    }
    $debugEntries = @($entries | Where-Object { (Split-Path $_ -Leaf).ToLower() -match $debugPattern })
    if ($debugEntries.Count -gt 0) {
        throw "$($app.Zip) carries the debug Visual C++ runtime: $($debugEntries -join ', ')"
    }

    $exeImports = Get-Dependencies -Path (Join-Path $folder $app.Exe) -Dumpbin $dumpbin.FullName
    $missingFromZip = @($exeImports | Where-Object {
        ($entries -notcontains $_) -and ($_ -notmatch $windowsApiSet) -and
        (-not (Test-Path (Join-Path $env:SystemRoot "System32\$_")))
    })
    if ($missingFromZip.Count -gt 0) {
        throw "$($app.Exe) needs $($missingFromZip -join ', ') and the ZIP does not carry it."
    }

    $sizeMb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
    Write-Host ("{0}: {1} files, {2} MB, runtime {3}" -f $app.Zip, $entries.Count, $sizeMb, ($required -join ' + '))
}

Write-Host 'Windows packages ready.'
