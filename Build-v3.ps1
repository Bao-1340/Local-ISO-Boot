[CmdletBinding()]
param([string]$Payload)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
$projectRoot=$PSScriptRoot
$build=Join-Path $root 'src\v2\installer'
$app=Join-Path $root 'src\v3\app'
$entry=Join-Path $root 'src\v3\installer\IsoBoot.ps1'
$boot=Join-Path $root 'src\boot'
$hash='23630439FCE90A2DF0FD5FBC745CCA07E9A871C5015BCA307AECAC2B3C449FB9'
if (-not $Payload) { $Payload=Join-Path $root 'vendor\cache\grubfmx64.efi' }
if (-not (Test-Path -LiteralPath $Payload -PathType Leaf) -or (Get-FileHash -LiteralPath $Payload).Hash -ne $hash) { throw 'Pinned GRUBFM image absent or mismatched.' }
$image=Join-Path $root 'vendor\cache\Ventoy_1.1.19_GPT_Local.img'
if (-not (Test-Path -LiteralPath $image -PathType Leaf)) { throw 'Pinned carrier missing. See docs/BUILD.md and run tools/prepare_boot.py.' }
$manifest=Get-Content -LiteralPath ([IO.Path]::ChangeExtension($image,'.json')) -Raw | ConvertFrom-Json
$imageHash=(Get-FileHash -LiteralPath $image).Hash
if ($manifest.version -ne '1.1.19' -or $imageHash -ine 'f456212eb28bcf9403124779b5f418b457656f187a720a6b349897fcb8826423' -or $manifest.image_sha256 -ine $imageHash -or (Get-Item -LiteralPath $image).Length -ne 101728768 -or $manifest.efi_sha256 -ine 'f1e5cd2fb9bb84aad8e968f28a772d62b929bdd118648d3b6fb44154021f11ca') { throw 'Unexpected Ventoy probe manifest or image hash.' }
$version='3.0.0'; $dist=Join-Path $root 'dist'; $exe=Join-Path $dist "LocalISOBoot_v$version.exe"
if (Test-Path -LiteralPath $exe) { throw "Version already exists: $exe" }
$stage=Join-Path $dist ('.build-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($stage)|Out-Null
$loader=Join-Path $stage 'launcher.efi'; $gzip=Join-Path $stage 'ventoy.img.gz'; $info=Join-Path $stage 'EngineInfo.cs'; $out=Join-Path $stage ([IO.Path]::GetFileName($exe))
try {
    & python (Join-Path $boot 'verify_map_options.py') $Payload
    if($LASTEXITCODE -ne 0){throw 'Pinned map parameter verification failed.'}
    & python (Join-Path $boot 'prepare_launcher_v2.py') $Payload $loader
    if($LASTEXITCODE -ne 0){throw 'EFI launcher preparation failed.'}
    $loaderHash=(Get-FileHash -LiteralPath $loader).Hash
    if($loaderHash -ine '46e169e4d97d8cc2cead62883305d581c29aa4d79fc67d3391f9e605145a5afc'){throw 'Launcher differs from pinned v2 UUID/config revision.'}
    . (Join-Path $build 'src\Common.ps1')
    $null=Assert-Payload $loader $loaderHash
    $null=Assert-Image $image $imageHash
    $source=[IO.File]::OpenRead($image)
    try { $dest=[IO.File]::Open($gzip,[IO.FileMode]::CreateNew); try { $zip=New-Object IO.Compression.GZipStream($dest,[IO.Compression.CompressionMode]::Compress,$true); try {$source.CopyTo($zip)} finally {$zip.Dispose()} } finally {$dest.Dispose()} } finally {$source.Dispose()}
    $compressedHash=(Get-FileHash -LiteralPath $gzip).Hash
    ('namespace BaoNMT.BootLocalISO {{ internal static class EngineInfo {{ public const string Hash="{0}"; public const string ImageHash="{1}"; public const string CompressedHash="{2}"; }} }}' -f $loaderHash,$imageHash,$compressedHash) | Set-Content -LiteralPath $info -Encoding ASCII
    $csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $args=@('/nologo','/target:winexe','/platform:x64','/optimize+',('/out:'+$out),('/win32manifest:'+(Join-Path $projectRoot 'src\app\app.manifest')),('/win32icon:'+(Join-Path $projectRoot 'src\app\assets\LocalISOBoot.ico')),'/r:System.dll','/r:System.Core.dll','/r:System.Drawing.dll','/r:System.Windows.Forms.dll',('/resource:'+(Join-Path $projectRoot 'LICENSE')+',license.GPL'),('/resource:'+(Join-Path $projectRoot 'COPYRIGHT.md')+',license.Copyright'),('/resource:'+(Join-Path $projectRoot 'THIRD_PARTY_NOTICES.md')+',license.ThirdParty'),('/resource:'+$entry+',engine.IsoBoot.ps1'),('/resource:'+(Join-Path $build 'src\Common.ps1')+',engine.Common.ps1'),('/resource:'+(Join-Path $build 'src\Firmware.cs')+',engine.Firmware.cs'),('/resource:'+$loader+',engine.grubfmx64.efi'),('/resource:'+$gzip+',engine.ventoy.img.gz'),(Join-Path $app 'Main.cs'),(Join-Path $app 'Localization.cs'),(Join-Path $app 'Activity.cs'),(Join-Path $app 'AssemblyInfo.cs'),$info)
    # Retain the upstream license files verbatim as individual embedded resources.
    $upstreamLicenses=Join-Path $projectRoot 'licenses\upstream'
    foreach($license in (Get-ChildItem -LiteralPath $upstreamLicenses -Recurse -File | Sort-Object FullName)) {
        $name=$license.FullName.Substring($upstreamLicenses.Length+1).Replace('\','.')
        $args+=('/resource:'+$license.FullName+',license.upstream.'+$name)
    }
    & $csc @args
    if($LASTEXITCODE -ne 0){throw "C# compilation failed: $LASTEXITCODE"}
    $env:BAONMT_SELF_TEST_LOG=Join-Path $dist 'self-test-v3.0.0.log'
    $test=Start-Process -FilePath $out -ArgumentList '--self-test' -WindowStyle Hidden -Wait -PassThru
    if(Test-Path -LiteralPath $env:BAONMT_SELF_TEST_LOG){Get-Content -LiteralPath $env:BAONMT_SELF_TEST_LOG}
    if($test.ExitCode -ne 0){throw "Embedded backend self-test failed: $($test.ExitCode)"}
    [IO.File]::Move($out,$exe)
    Write-Host 'Build and launcher/image/backend self-test: PASS' -ForegroundColor Green
    Write-Host "EFI bytes required: $((Get-Item -LiteralPath $loader).Length+4MB) (includes reserve)"
    Get-Item -LiteralPath $exe | Select-Object Name,Length,FullName
    Get-FileHash -LiteralPath $exe
} finally {
    foreach($f in @($loader,$gzip,$info,$out)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    if([IO.Directory]::Exists($stage)){[IO.Directory]::Delete($stage,$false)}
}

