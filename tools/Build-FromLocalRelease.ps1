# Copyright (c) 2026 BaoNMT. SPDX-License-Identifier: GPL-3.0-or-later
# Build locally using release files obtained separately by the user.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$VentoyRelease,
    [Parameter(Mandatory=$true)][string]$GrubFmEfi,
    [ValidateSet("v1","v2","v3")][string]$Edition="v2"
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$ventoy=(Resolve-Path -LiteralPath $VentoyRelease).Path
$grub=(Resolve-Path -LiteralPath $GrubFmEfi).Path
$expected='23630439FCE90A2DF0FD5FBC745CCA07E9A871C5015BCA307AECAC2B3C449FB9'
if((Get-FileHash -LiteralPath $grub).Hash -ne $expected){throw 'Unexpected GRUBFM input. Obtain the pinned English v7.4.0 release.'}
$buildScript=if($Edition -eq 'v1'){'Build.ps1'}else{"Build-$Edition.ps1"}
$version=if($Edition -eq 'v1'){'1.0'}else{[regex]::Match((Get-Content -LiteralPath (Join-Path $root $buildScript) -Raw),"\`$version='([0-9.]+)'").Groups[1].Value}
if(-not $version){throw 'Unable to determine requested build version.'}
$exe=Join-Path $root "dist\LocalISOBoot_v$version.exe"
if(Test-Path -LiteralPath $exe){throw 'Existing build detected; archive it explicitly before building again.'}
$cache=Join-Path $root 'vendor\cache'
$null=New-Item -ItemType Directory -Force -Path $cache
$cached=Join-Path $cache 'grubfmx64.efi'
if(Test-Path -LiteralPath $cached){
    if((Get-FileHash -LiteralPath $cached).Hash -ne $expected){throw 'Existing GRUBFM cache differs; inspect it before retrying.'}
}else{[IO.File]::Copy($grub,$cached,$false)}
& python (Join-Path $PSScriptRoot 'prepare_boot.py') --ventoy-release $ventoy
if($LASTEXITCODE -ne 0){throw 'Ventoy input preparation failed.'}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root $buildScript)
if($LASTEXITCODE -ne 0){throw 'Local EXE build failed.'}
Write-Host 'Local build complete; no firmware changes made.' -ForegroundColor Yellow
