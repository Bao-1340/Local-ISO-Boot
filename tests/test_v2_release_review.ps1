$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\v2\installer\src\Common.ps1')
function Assert($condition,[string]$message) { if (-not $condition) { throw $message } }
$scriptPath=Join-Path $PSScriptRoot '..\src\v2\installer\IsoBoot.ps1'
# The early guard must reject all changes before loading firmware APIs.
foreach($action in @('Install','Upgrade','Repair','Uninstall','Move','Rename','BootNext','Backup','Restore','SelfTest')) {
    $rejected=$false
    try { & $scriptPath -Action $action -SkipCarrierExtraction -Apply } catch { $rejected=$_.Exception.Message -like '*Carrier extraction is required*' }
    Assert $rejected "Unsafe carrier omission accepted: $action"
}
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-release-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($fixture)|Out-Null
try {
    & {
        $script:StateDir=$fixture
        function Assert-PrivateDirectory([string]$Path) { if($Path -ne $fixture){throw 'Unexpected path'} }
        $hist=Join-Path $fixture 'history.tsv'
        Write-History 'TEST_VERIFIED'
        Assert (([IO.File]::ReadAllText($hist)) -match 'TEST_VERIFIED') 'History not saved.'
        [IO.File]::Delete($hist)
        [IO.Directory]::CreateDirectory($hist)|Out-Null
        $warning=@(Write-History 'TEST_FAILURE' 3>&1)
        Assert (($warning -join ' ') -match 'History log could not be saved') 'History failure must emit a nonfatal warning.'
        [IO.Directory]::Delete($hist,$false)
    }
    & {
        $parent=Join-Path $fixture 'LocalISOBoot-v2'; $folder=Join-Path $parent 'engine-0123456789abcdef0123456789abcdef'; $path=Join-Path $folder 'ventoy.img'; $stage=Join-Path $folder 'ventoy.stage'
        [IO.Directory]::CreateDirectory($folder)|Out-Null
        [IO.File]::WriteAllText($stage,'verified content')
        $state=[pscustomobject]@{ImageHash=(Get-FileHash -LiteralPath $stage).Hash}
        $v=[pscustomobject]@{Free=200MB}
        $script:calls=0
        function Repair-EngineAccess($s,$v) { $script:calls++; if($script:calls -eq 2){ throw 'Injected post-move ACL failure' } }
        function Get-EngineRoot($v) {$parent}
        function Prepare-EngineRoot($p){}
        function Get-EnginePath($s,$v){$path}
        function Assert-PrivateDirectory($p){}
        function New-EngineDirectory($p){}
        $caught=$false
        try { Ensure-Image $state $v (Join-Path $fixture 'nonexistent-source.img') } catch {$caught=$_.Exception.Message -like '*Injected post-move ACL failure*'}
        Assert $caught 'Post-move failure not propagated accurately.'
        Assert ([IO.File]::Exists($path) -and -not [IO.File]::Exists($stage)) 'Verified image was not retained.'
        Assert ((Get-FileHash -LiteralPath $path).Hash -eq $state.ImageHash) 'Verified image changed.'
        [IO.File]::Delete($path); [IO.Directory]::Delete($folder,$false); [IO.Directory]::Delete($parent,$false)
    }
    Write-Host 'RELEASE_REGRESSION_PASS: carrier omission guards, nonfatal history, staged image recovery.'
} finally { if([IO.Directory]::Exists($fixture)){[IO.Directory]::Delete($fixture,$false)} }
