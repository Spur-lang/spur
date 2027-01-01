# Standalone Windows installer for Spur (https://spur-lang.org/install.ps1)
#   irm https://spur-lang.org/install.ps1 | iex
#   & ([scriptblock]::Create((irm https://spur-lang.org/install.ps1))) -InstallLlvm
[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$Archive = "",
    [string]$InstallDir = $(if ($env:SPUR_HOME) { $env:SPUR_HOME } else { Join-Path $env:LOCALAPPDATA "spur" }),
    [switch]$Force,
    [switch]$InstallLlvm,
    [switch]$SkipClang
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$ReleasesUrl = "https://github.com/Spur-lang/spur/releases"
$SourceBuildUrl = "https://github.com/Spur-lang/spur#building-from-source"

function Stop-SpurInstall {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$Detail = "",
        [switch]$ShowRecovery
    )
    [Console]::Error.WriteLine("spur: $Message")
    if ($Detail) {
        [Console]::Error.WriteLine("spur: $Detail")
    }
    if ($ShowRecovery) {
        [Console]::Error.WriteLine("spur: check available releases: $ReleasesUrl")
        [Console]::Error.WriteLine("spur: or build from source:     $SourceBuildUrl")
    }
    if (-not [string]::IsNullOrEmpty($PSCommandPath)) {
        exit 1
    }
    throw "Spur installation failed: $Message"
}

function Get-HttpStatusCode {
    param($Exception)
    try {
        if ($null -ne $Exception -and $null -ne $Exception.Response) {
            $code = $Exception.Response.StatusCode
            if ($null -ne $code) {
                return [int]$code
            }
        }
    } catch {
        # Fall through to unknown status.
    }
    return 0
}

function Invoke-SpurDownload {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$OutFile,
        [Parameter(Mandatory = $true)][string]$NotFoundMessage,
        [Parameter(Mandatory = $true)][string]$NotFoundDetail
    )
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $OutFile
    } catch {
        $status = Get-HttpStatusCode $_.Exception
        if (Test-Path -LiteralPath $OutFile) {
            Remove-Item -LiteralPath $OutFile -Force -ErrorAction SilentlyContinue
        }
        if ($status -eq 404) {
            Stop-SpurInstall -Message "$NotFoundMessage (HTTP 404)" -Detail $NotFoundDetail -ShowRecovery
        } elseif ($status -gt 0) {
            Stop-SpurInstall -Message "failed to download $Uri (HTTP $status)" -Detail $_.Exception.Message -ShowRecovery
        } else {
            Stop-SpurInstall -Message "failed to download $Uri" -Detail $_.Exception.Message -ShowRecovery
        }
    }
}

function Test-IsInteractiveConsole {
    try {
        if (-not [Environment]::UserInteractive) { return $false }
        if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
        return ($null -ne $Host -and $null -ne $Host.UI -and $null -ne $Host.UI.RawUI)
    } catch {
        return $false
    }
}

function Add-UserPathEntry([string]$Dir) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entries = if ($userPath) { @($userPath -split ";" | Where-Object { $_ -ne "" }) } else { @() }
    if (-not ($entries | Where-Object { $_.TrimEnd("\") -ieq $Dir.TrimEnd("\") })) {
        [Environment]::SetEnvironmentVariable("Path", (($entries + $Dir) -join ";"), "User")
        $env:Path = "$env:Path;$Dir"
        Write-Host "spur: added $Dir to User PATH (restart your terminal to pick it up)"
    }
}

function Install-LlvmWithWinget([string]$LlvmBin) {
    Write-Host "spur: installing LLVM/Clang via winget..."
    & winget install -e --id LLVM.LLVM --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath (Join-Path $LlvmBin "clang.exe"))) {
        if (Test-Path -LiteralPath $LlvmBin) { Add-UserPathEntry $LlvmBin }
        Write-Host "spur: LLVM/Clang installed"
    } else {
        Write-Host "spur: warning: winget install exited with $LASTEXITCODE; install LLVM/Clang manually with: winget install LLVM.LLVM"
        Write-Host "spur: or download from https://releases.llvm.org/"
    }
}

if ($Version -and $Archive) {
    Stop-SpurInstall -Message "specify either -Version or -Archive, not both."
}
if ($InstallLlvm -and $SkipClang) {
    Stop-SpurInstall -Message "specify either -InstallLlvm or -SkipClang, not both."
}

$arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
if ($arch -ne "X64" -and -not $Archive) {
    Stop-SpurInstall `
        -Message "no prebuilt Windows release is published for architecture '$arch'." `
        -Detail "prebuilt Windows releases currently target x86_64 (X64)." `
        -ShowRecovery
}

$baseUrl = if ($env:SPUR_RELEASE_BASE_URL) {
    $env:SPUR_RELEASE_BASE_URL.TrimEnd("/")
} elseif ($env:SPUR_RELEASE_BASE) {
    $env:SPUR_RELEASE_BASE.TrimEnd("/")
} else {
    $ReleasesUrl
}

$workDir = Join-Path ([System.IO.Path]::GetTempPath()) ("spur-install-" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $workDir -Force | Out-Null

try {
    if ($Archive) {
        if (-not (Test-Path -LiteralPath $Archive)) {
            Stop-SpurInstall -Message "archive not found: $Archive"
        }
        $zipPath = (Resolve-Path -LiteralPath $Archive).Path
        $shaPath = "$zipPath.sha256"
        if (-not (Test-Path -LiteralPath $shaPath)) {
            Stop-SpurInstall -Message "checksum missing beside archive: $shaPath"
        }
    } else {
        if (-not $Version) {
            $versionFile = Join-Path $workDir "VERSION"
            $versionUri = "$baseUrl/latest/download/VERSION"
            Invoke-SpurDownload `
                -Uri $versionUri `
                -OutFile $versionFile `
                -NotFoundMessage "no published Spur release was found at $versionUri" `
                -NotFoundDetail "prebuilt release binaries may not be published yet."
            $Version = (Get-Content -LiteralPath $versionFile -TotalCount 1).Trim()
        }
        $Version = $Version.TrimStart("v")
        if ($Version -notmatch '^[0-9A-Za-z.-]+$') {
            Stop-SpurInstall -Message "invalid version string: '$Version'"
        }
        $fileName = "spur-$Version-windows-x86_64.zip"
        $zipPath = Join-Path $workDir $fileName
        $shaPath = Join-Path $workDir "$fileName.sha256"
        $zipUri = "$baseUrl/download/v$Version/$fileName"
        $shaUri = "$baseUrl/download/v$Version/$fileName.sha256"
        Write-Host "spur: downloading $fileName"
        Invoke-SpurDownload `
            -Uri $zipUri `
            -OutFile $zipPath `
            -NotFoundMessage "no prebuilt archive '$fileName' was found at $zipUri" `
            -NotFoundDetail "release v$Version may not exist or may not include windows-x86_64 binaries."
        Invoke-SpurDownload `
            -Uri $shaUri `
            -OutFile $shaPath `
            -NotFoundMessage "missing checksum file for '$fileName' at $shaUri" `
            -NotFoundDetail "the release assets for v$Version appear incomplete."
    }

    $expectedHash = (((Get-Content -LiteralPath $shaPath -TotalCount 1).Trim()) -split '\s+')[0].ToLowerInvariant()
    $actualHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) {
        Stop-SpurInstall -Message "checksum mismatch: got $actualHash, expected $expectedHash"
    }
    Write-Host "spur: checksum verified"

    $extractDir = Join-Path $workDir "extract"
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force
    $roots = @(Get-ChildItem -LiteralPath $extractDir -Directory -Filter "spur-*")
    if ($roots.Count -ne 1) {
        Stop-SpurInstall -Message "unexpected archive structure in $zipPath"
    }
    $releaseRoot = $roots[0].FullName
    if (-not (Test-Path -LiteralPath (Join-Path $releaseRoot "bin\spur.exe"))) {
        Stop-SpurInstall -Message "archive does not contain bin\spur.exe"
    }
    if ((Test-Path -LiteralPath $InstallDir) -and (-not $Force)) {
        $existing = @(Get-ChildItem -LiteralPath $InstallDir -Force)
        if ($existing.Count -gt 0 -and -not (Test-Path -LiteralPath (Join-Path $InstallDir "bin\spur.exe"))) {
            Stop-SpurInstall -Message "InstallDir '$InstallDir' holds other files; pass -Force or choose another directory."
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
        $hasWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
        if (Test-Path -LiteralPath (Join-Path $llvmBin "clang.exe")) {
            Add-UserPathEntry $llvmBin
        } elseif ($SkipClang) {
            Write-Host "spur: note: clang not found (skipped via -SkipClang); install via: winget install LLVM.LLVM"
        } elseif ($InstallLlvm) {
            if ($hasWinget) {
                Install-LlvmWithWinget $llvmBin
            } else {
                Write-Host "spur: warning: -InstallLlvm was requested, but winget is unavailable."
                Write-Host "spur: install LLVM/Clang from https://releases.llvm.org/ (or 'choco install llvm' / 'scoop install llvm') and add C:\Program Files\LLVM\bin to PATH."
            }
        } elseif ($hasWinget -and (Test-IsInteractiveConsole)) {
            $reply = ""
            try {
                $reply = Read-Host "spur: clang is needed for native builds. Run 'winget install LLVM.LLVM' now? [y/N]"
            } catch {
                $reply = ""
            }
            if ($reply -match '^(y|yes)$') {
                Install-LlvmWithWinget $llvmBin
            } else {
                Write-Host "spur: note: clang was not installed (needed for 'spur build' and 'spur test --native')."
                Write-Host "spur: install it later with: winget install LLVM.LLVM"
            }
        } else {
            Write-Host "spur: note: clang was not found (needed for 'spur build' and 'spur test --native')."
            if ($hasWinget) {
                Write-Host "spur: install LLVM/Clang with: winget install LLVM.LLVM"
                Write-Host "spur: (or re-run this installer with -InstallLlvm to install automatically)"
            } else {
                Write-Host "spur: install LLVM/Clang with: winget install LLVM.LLVM"
                Write-Host "spur: or download from https://releases.llvm.org/ (choco install llvm / scoop install llvm) and add C:\Program Files\LLVM\bin to PATH."
            }
        }
    }

    $installedVersion = if (Test-Path -LiteralPath (Join-Path $InstallDir "VERSION")) {
        (Get-Content -LiteralPath (Join-Path $InstallDir "VERSION") -TotalCount 1).Trim()
    } else { $Version }
    Write-Host "spur: installed Spur $installedVersion in $InstallDir"
    Write-Host "spur: try: spur --help"
} finally {
    if (Test-Path -LiteralPath $workDir) { Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue }
}
