# Copyright (c) 2026 BaoNMT. SPDX-License-Identifier: GPL-3.0-or-later
# Downloads source-only candidates for local compliance audit; never builds/runs them.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$dest=Join-Path $root '_release_stage\dependency-candidates'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
$prefix='ea502952d'
$commit=Invoke-RestMethod -Uri "https://api.github.com/repos/a1ive/grub/commits/$prefix" -Headers @{'User-Agent'='LocalISOBoot-Source-Audit'}
if($commit.sha -notmatch '^[0-9a-f]{40}$' -or -not $commit.sha.StartsWith($prefix)){throw 'Could not resolve the observed GRUB commit prefix.'}
$sources=@(
    @{name="a1ive-grub-$($commit.sha).tar.gz";url="https://codeload.github.com/a1ive/grub/tar.gz/$($commit.sha)"},
    @{name='grub-2.04.tar.xz';url='https://ftp.gnu.org/gnu/grub/grub-2.04.tar.xz'},
    @{name='edk2-stable201911.zip';url='https://codeload.github.com/tianocore/edk2/zip/edk2-stable201911'},
    @{name='busybox-1.32.0.tar.bz2';url='https://busybox.net/downloads/busybox-1.32.0.tar.bz2'},
    @{name='busybox-1.30.0.tar.bz2';url='https://busybox.net/downloads/busybox-1.30.0.tar.bz2'},
    @{name='busybox-1.27.1.tar.bz2';url='https://busybox.net/downloads/busybox-1.27.1.tar.bz2'},
    @{name='busybox-1.31.0.tar.bz2';url='https://busybox.net/downloads/busybox-1.31.0.tar.bz2'},
    @{name='dietlibc-0.34.tar.xz';url='https://github.com/ventoy/vtoytoolchain/releases/download/1.0/dietlibc-0.34.tar.xz'},
    @{name='musl-1.2.1.tar.gz';url='https://musl.libc.org/releases/musl-1.2.1.tar.gz'},
    @{name='libfuse-2.9.9.zip';url='https://codeload.github.com/libfuse/libfuse/zip/fuse-2.9.9'},
    @{name='syslinux-6.03.tar.gz';url='https://mirrors.edge.kernel.org/pub/linux/utils/boot/syslinux/syslinux-6.03.tar.gz'}
)
$report=@()
foreach($src in $sources){
    $path=Join-Path $dest $src.name
    $tmp=$path+'.download'
    try {
        if(-not (Test-Path -LiteralPath $path)){
            if(Test-Path -LiteralPath $tmp){throw "Partial file already exists: $tmp; inspect or remove it before retry."}
            Invoke-WebRequest -UseBasicParsing -Uri $src.url -OutFile $tmp
            if((Get-Item -LiteralPath $tmp).Length -eq 0){throw 'Empty file.'}
            # Check the container magic to avoid silently accepting an HTML error page.
            $stream=[IO.File]::OpenRead($tmp); try {$b=New-Object byte[] 6; $n=$stream.Read($b,0,6)} finally{$stream.Dispose()}
            $magic=[BitConverter]::ToString($b)
            if($n -lt 6 -or $magic -notmatch '^(1F-8B-|FD-37-7A-58-5A-00|42-5A-68-|50-4B-03-04-)'){throw "Unexpected source archive signature: $magic"}
            [IO.File]::Move($tmp,$path)
        }
        $report+=@{name=$src.name;url=$src.url;sha256=(Get-FileHash -LiteralPath $path).Hash;status='candidate, correspondence unverified'}
    } catch {
        Write-Warning ($src.name+': '+$_.Exception.Message)
        $report+=@{name=$src.name;url=$src.url;status='failed';error=$_.Exception.Message}
    }
}
$report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $dest 'candidate-downloads.json') -Encoding UTF8
Write-Host 'Collection attempt complete. Not a license clearance or complete corresponding source.' -ForegroundColor Yellow
