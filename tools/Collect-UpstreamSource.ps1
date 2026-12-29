# Copyright (c) 2026 BaoNMT. SPDX-License-Identifier: GPL-3.0-or-later
# Collect candidate upstream source in an ignored directory. Not a compliance certification.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$dest=Join-Path $root '_release_stage\upstream'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
$null=Get-Command git -ErrorAction Stop
$repos=@(
    @{Name='Ventoy';Url='https://github.com/ventoy/Ventoy.git';Tag='v1.1.19'},
    @{Name='grub2-filemanager';Url='https://github.com/a1ive/grub2-filemanager.git';Tag='v7.4.0'}
)
$report=@()
foreach($repo in $repos){
    $path=Join-Path $dest $repo.Name
    if(Test-Path -LiteralPath $path){throw "Existing checkout: $path. Inspect or rename it before retrying; no existing data will be overwritten."}
    & git clone --depth 1 --branch $repo.Tag --recurse-submodules -- $repo.Url $path
    if($LASTEXITCODE -ne 0){throw "Clone failed for $($repo.Name). Check connectivity and tag; no source certification performed."}
    $sha=& git -C $path rev-parse HEAD
    if($LASTEXITCODE -ne 0){throw 'Unable to read commit ID.'}
    $tagsha=& git -C $path rev-parse "$($repo.Tag)^{commit}"
    if($LASTEXITCODE -ne 0 -or $tagsha -ne $sha){throw 'Tag does not match checkout.'}
    $modules=@(& git -C $path submodule status --recursive)
    if($LASTEXITCODE -ne 0 -or ($modules | Where-Object {$_ -match '^[-+U]'})){throw 'Submodule status unresolved.'}
    $report+= @{name=$repo.Name;url=$repo.Url;tag=$repo.Tag;commit=$sha;submodules=$modules}
    $report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dest 'candidate-revisions.json') -Encoding UTF8
}
Write-Host 'Candidate sources collected. Complete docs/SOURCE_COMPLIANCE.md before packaging or publishing.' -ForegroundColor Yellow
