param([string]$Exe=(Join-Path $PSScriptRoot '..\dist\LocalISOBoot_v2.0.9.exe'))
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
$a=[Reflection.Assembly]::LoadFrom((Resolve-Path $Exe))
$t=$a.GetType('BaoNMT.BootLocalISO.MainForm',$true)
$inspect=$t.GetMethod('InspectIso',[Reflection.BindingFlags]'Static,NonPublic')
$scan=$t.GetMethod('ScanIso',[Reflection.BindingFlags]'Static,NonPublic')
$dir=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-iso-fixture-'+[guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
$iso=Join-Path $dir 'sample.iso';$other=Join-Path $dir 'ignore.txt'
try {
    $b=New-Object byte[] (64*2048)
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('CD001'),0,$b,16*2048+1,5)
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('EL TORITO SPECIFICATION'),0,$b,16*2048+7,23)
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('NSR02'),0,$b,17*2048+1,5)
    [IO.File]::WriteAllBytes($iso,$b);[IO.File]::WriteAllText($other,'not ISO')
    $r=$inspect.Invoke($null,[object[]]@([string]$iso));if ($r -notmatch 'ISO9660: detected' -or $r -notmatch 'UDF: detected' -or $r -notmatch 'El Torito boot record: detected') { throw "ISO inspection fixture failed: $r" }
    $result=$scan.Invoke($null,[object[]]@([string]$dir,[Threading.CancellationToken]::None));if (@($result).Count -ne 1) { throw 'ISO scan returned wrong count.' }
    $none=$inspect.Invoke($null,[object[]]@([string]$other));if ($none -notmatch 'ISO9660: not detected') { throw 'Non-ISO incorrectly identified.' }
    Write-Host 'V2_ISO_FIXTURES_PASS: scan, filtering, ISO9660, UDF and El Torito signature checks.'
} finally {foreach($p in @($iso,$other)){if([IO.File]::Exists($p)){[IO.File]::Delete($p)}};[IO.Directory]::Delete($dir,$false)}
