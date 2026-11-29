# Copied from Gluttony app/release.ps1 at c1ed705; Pride's names, no Qt Multimedia, FFmpeg or chime check; the run grabs Today on the seeded stub.
# Builds the Release app and packages it for Windows: Pride.exe with its Qt, the MSVC runtime, and no
# config\secrets.json (each install brings its own; README). Then checks the package: the files it must carry, and a
# run against the seeded stub with nothing else on its PATH that grabs Today. Paths default to the owner's machine;
# override with PRIDE_QT / PRIDE_QT_TOOLS / PRIDE_VCVARS, as tests\build.ps1 does. -SkipCheck packages without the run.
param([switch]$SkipCheck)
$ErrorActionPreference = 'Stop'
$qt     = if ($env:PRIDE_QT)       { $env:PRIDE_QT }       else { 'D:\allNewQT6\6.11.1\msvc2022_64' }
$tools  = if ($env:PRIDE_QT_TOOLS) { $env:PRIDE_QT_TOOLS } else { 'D:\allNewQT6\Tools' }
$vcvars = if ($env:PRIDE_VCVARS)   { $env:PRIDE_VCVARS }   else { 'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat' }
$src    = $PSScriptRoot
$build  = Join-Path $src 'build\release'
$version = (Select-String -Path (Join-Path $src 'CMakeLists.txt') -Pattern 'project\(Pride VERSION ([0-9.]+)').Matches[0].Groups[1].Value
$name   = "Pride-$version-windows-x64"
$out    = Join-Path $src "build\$name"
$zip    = "$out.zip"

$env:PATH = "$tools\CMake_64\bin;$tools\Ninja;$qt\bin;$env:PATH"
cmd /c "`"$vcvars`" >nul && cmake -S `"$src`" -B `"$build`" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=$qt -DPRIDE_BUILD_TESTS=OFF && cmake --build `"$build`""
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if (Test-Path $out) { Remove-Item -Recurse -Force $out }
if (Test-Path $zip) { Remove-Item -Force $zip }
New-Item -ItemType Directory $out | Out-Null
Copy-Item (Join-Path $build 'appPride.exe') (Join-Path $out 'Pride.exe')
# --qmldir lets windeployqt follow the pages' imports into Qt Quick, Controls and the rest.
& "$qt\bin\windeployqt.exe" --release --qmldir (Join-Path $src 'qml') --no-translations (Join-Path $out 'Pride.exe')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# The MSVC runtime beside the exe, so a friend's machine needs no redistributable installed.
$vc  = Split-Path (Split-Path (Split-Path $vcvars -Parent) -Parent) -Parent
$crt = Get-ChildItem "$vc\Redist\MSVC\*\x64\Microsoft.VC143.CRT" -Directory | Sort-Object FullName -Descending | Select-Object -First 1
if (-not $crt) { throw "no MSVC runtime under $vc\Redist\MSVC" }
Copy-Item "$($crt.FullName)\*.dll" $out

# The example says what a secrets.json holds; the real one never travels in the package.
New-Item -ItemType Directory (Join-Path $out 'config') | Out-Null
Copy-Item (Join-Path $src 'config\secrets.example.json') (Join-Path $out 'config')

# windeployqt 6.11 puts the plugin folders beside the exe (platforms\, imageformats\), not under plugins\;
# Qt finds them there.
$needed = @('Pride.exe', 'Qt6Core.dll', 'Qt6Quick.dll', 'Qt6Network.dll', 'msvcp140.dll', 'vcruntime140.dll',
            'platforms\qwindows.dll', 'imageformats\qjpeg.dll', 'qml\QtQuick\Controls')
$missing = @($needed | Where-Object { -not (Test-Path (Join-Path $out $_)) })
if ($missing) { throw "the package is missing: $($missing -join ', ')" }

if (-not $SkipCheck) {
    $check = Join-Path $env:TEMP 'pride-release-check'
    if (Test-Path $check) { Remove-Item -Recurse -Force $check }
    New-Item -ItemType Directory $check | Out-Null
    & (Join-Path $src 'tests\stub\grab.ps1') -Out (Join-Path $check 'today.png') -Exe (Join-Path $out 'Pride.exe') -Seed -Page today-page
    if (-not (Test-Path (Join-Path $check 'today.png'))) { throw 'the packaged app did not start (no grab)' }
    Write-Host "Checked: the package starts with no Qt on its PATH ($check\today.png)."
}

# Checked last, so it also covers anything the check run above wrote into the package.
if (Test-Path (Join-Path $out 'config\secrets.json')) { throw 'the package must never carry a secrets.json' }
Compress-Archive -Path "$out\*" -DestinationPath $zip
Write-Host "Packaged $zip"
