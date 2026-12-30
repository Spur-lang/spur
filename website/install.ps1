# Standalone Windows installer for https://spur-lang.org/install.ps1
#   irm https://spur-lang.org/install.ps1 | iex
[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$Archive = "",
    [string]$InstallDir = $(if ($env:SPUR_HOME) { $env:SPUR_HOME } else { Join-Path $env:LOCALAPPDATA "spur" }),
    [switch]$Force,
    [switch]$SkipClang
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

function Add-UserPathEntry([string]$Dir) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entries = if ($userPath) { @($userPath -split ";" | Where-Object { $_ -ne "" }) } else { @() }
    if (-not ($entries | Where-Object { $_.TrimEnd("\") -ieq $Dir.TrimEnd("\") })) {
        [Environment]::SetEnvironmentVariable("Path", (($entries + $Dir) -join ";"), "User")
        $env:Path = "$env:Path;$Dir"
        Write-Host "spur: added $Dir to User PATH (restart your terminal to pick it up)"
    }
}

if ($Version -and $Archive) { throw "spur: specify either -Version or -Archive, not both." }
$arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
if ($arch -ne "X64") { throw "spur: Windows releases target x86_64 (detected: $arch)." }
$baseUrl = if ($env:SPUR_RELEASE_BASE_URL) { $env:SPUR_RELEASE_BASE_URL.TrimEnd("/") } else { "https://github.com/Spur-lang/spur/releases" }
$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ("spur-install-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $workDir -Force | Out-Null

try {
    if ($Archive) {
        if (-not (Test-Path -LiteralPath $Archive)) { throw "spur: archive not found: $Archive" }
        $zipPath = (Resolve-Path -LiteralPath $Archive).Path
        $shaPath = "$zipPath.sha256"
        if (-not (Test-Path -LiteralPath $shaPath)) { throw "spur: checksum missing beside archive: $shaPath" }
    } else {
        if (-not $Version) {
            $versionFile = Join-Path $workDir "VERSION"
            Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/latest/download/VERSION" -OutFile $versionFile
            $Version = (Get-Content -LiteralPath $versionFile -TotalCount 1).Trim()
        }
        $Version = $Version.TrimStart("v")
        if ($Version -notmatch '^[0-9A-Za-z.-]+$') { throw "spur: invalid version string: $Version" }
        $fileName = "spur-$Version-windows-x86_64.zip"
        $zipPath = Join-Path $workDir $fileName
        $shaPath = Join-Path $workDir "$fileName.sha256"
        Write-Host "spur: downloading $fileName"
        Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/download/v$Version/$fileName" -OutFile $zipPath
        Invoke-WebRequest -UseBasicParsing -Uri "$baseUrl/download/v$Version/$fileName.sha256" -OutFile $shaPath
    }

    $expectedHash = (((Get-Content -LiteralPath $shaPath -TotalCount 1).Trim()) -split '\s+')[0].ToLowerInvariant()
    $actualHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) { throw "spur: checksum mismatch: got $actualHash, expected $expectedHash" }
    Write-Host "spur: checksum verified"

    $extractDir = Join-Path $workDir "extract"
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
    $roots = @(Get-ChildItem -LiteralPath $extractDir -Directory -Filter "spur-*")
    if ($roots.Count -ne 1) { throw "spur: unexpected archive structure in $zipPath" }
    $releaseRoot = $roots[0].FullName
    if (-not (Test-Path -LiteralPath (Join-Path $releaseRoot "bin\spur.exe"))) {
        throw "spur: archive does not contain bin\spur.exe"
    }
    if ((Test-Path -LiteralPath $InstallDir) -and (-not $Force)) {
        $existing = @(Get-ChildItem -LiteralPath $InstallDir -Force)
        if ($existing.Count -gt 0 -and -not (Test-Path -LiteralPath (Join-Path $InstallDir "bin\spur.exe"))) {
            throw "spur: InstallDir '$InstallDir' holds other files; pass -Force or choose another directory."
        }
    }

    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Get-ChildItem -LiteralPath $releaseRoot -Force | ForEach-Object {
        $dest = Join-Path $InstallDir $_.Name
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        Move-Item -LiteralPath $_.FullName -Destination $dest
    }
    $binDir = Join-Path $InstallDir "bin"
    $spur3Exe = Join-Path $binDir "spur3.exe"
    if (-not (Test-Path -LiteralPath $spur3Exe)) {
        Copy-Item -LiteralPath (Join-Path $binDir "spur.exe") -Destination $spur3Exe -Force
    }
    Add-UserPathEntry $binDir

    if (-not (Get-Command clang -ErrorAction SilentlyContinue)) {
        $llvmBin = "C:\Program Files\LLVM\bin"
        if (Test-Path -LiteralPath (Join-Path $llvmBin "clang.exe")) {
            Add-UserPathEntry $llvmBin
        } elseif ($SkipClang) {
            Write-Host "spur: note: clang not found (skipped via -SkipClang); install via: winget install -e --id LLVM.LLVM"
        } elseif (Get-Command winget -ErrorAction SilentlyContinue) {
            Write-Host "spur: clang not found; installing LLVM/Clang via winget..."
            & winget install -e --id LLVM.LLVM --accept-package-agreements --accept-source-agreements
            if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath (Join-Path $llvmBin "clang.exe"))) {
                if (Test-Path -LiteralPath $llvmBin) { Add-UserPathEntry $llvmBin }
                Write-Host "spur: LLVM/Clang installed"
            } else {
                Write-Host "spur: warning: winget install exited with $LASTEXITCODE; install LLVM/Clang from https://releases.llvm.org/"
            }
        } else {
            Write-Host "spur: note: clang not found and winget is unavailable (required for native builds)."
            Write-Host "spur: install LLVM/Clang from https://releases.llvm.org/ (or 'choco install llvm' / 'scoop install llvm') and add C:\Program Files\LLVM\bin to PATH."
        }
    }

    $installedVersion = if (Test-Path -LiteralPath (Join-Path $InstallDir "VERSION")) {
        (Get-Content -LiteralPath (Join-Path $InstallDir "VERSION") -TotalCount 1).Trim()
    } else { $Version }
    Write-Host "spur: installed SPUR $installedVersion in $InstallDir"
    Write-Host "spur: try: spur --help"
} finally {
    if (Test-Path -LiteralPath $workDir) { Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue }
}
