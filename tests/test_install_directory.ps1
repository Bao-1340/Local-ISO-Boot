# Offline path-selection fixtures; never inspect or modify firmware/ESP.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\installer\src\Common.ps1')
$testRoot=Join-Path ([IO.Path]::GetTempPath()) ('LocalISOBoot-path-test-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($testRoot) | Out-Null
$script:NewStateDir=Join-Path $testRoot 'LocalISOBoot'
$script:LegacyStateDir=Join-Path $testRoot 'BaoNMT_BootLocalISO_v5'
try {
    Select-InstallDirectory
    if ($script:StateDir -ne $script:NewStateDir) { throw 'Fresh install must use the new data path.' }
    [IO.Directory]::CreateDirectory($script:LegacyStateDir) | Out-Null
    Select-InstallDirectory
    if ($script:StateDir -ne $script:LegacyStateDir -or $script:ImageTarget -ne (Join-Path $script:LegacyStateDir 'ventoy.img')) { throw 'Legacy install must use its original path.' }
    [IO.Directory]::CreateDirectory($script:NewStateDir) | Out-Null
    $blocked=$false
    try { Select-InstallDirectory } catch { if($_.Exception.Message -match 'Both new and legacy'){$blocked=$true}else{throw} }
    if(-not $blocked){throw 'Ambiguous paths were accepted.'}
    [IO.Directory]::Delete($script:LegacyStateDir,$false)
    Select-InstallDirectory
    if($script:StateDir -ne $script:NewStateDir -or $script:StateFile -ne (Join-Path $script:NewStateDir 'state.json')){throw 'New existing install was not selected.'}
    Write-Host 'PASS: fresh, legacy, ambiguous and new existing path selection.'
} finally {
    foreach($dir in @($script:LegacyStateDir,$script:NewStateDir,$testRoot)){if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir,$false)}}
}
