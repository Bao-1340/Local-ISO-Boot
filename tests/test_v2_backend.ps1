[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\v2\installer\src\Common.ps1')
function Assert($condition,[string]$message) { if (-not $condition) { throw $message } }
function Assert-Reject([scriptblock]$body) { $ok=$false;try { & $body }catch {$ok=$true};Assert $ok 'Expected rejection.' }
$p=[pscustomobject]@{Esp=[pscustomobject]@{PartitionNumber=1;Offset=1048576;Size=104857600};Disk=[pscustomobject]@{LogicalSectorSize=512};PartitionGuid=[guid]'59e40300-1254-4dce-9ea2-9f5ec7c05872'}
$state=[pscustomobject]@{Schema=5;Version='2.0';PartitionGuid=$p.PartitionGuid.ToString();Entry='Boot000A';Label='LocalISO Boot v2.0';Option=(Encode-Bytes (New-Option $p 'LocalISO Boot v2.0'));Hash=('A'*64);ImageHash=('B'*64);EngineGuid='af19759c-cdbc-405f-b884-3cbe4b618145';EngineUuid='1234567890ABCDEF';EngineFolder='LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef'}
$null=Assert-State $state $p
Assert ((Get-EngineConfig $state) -match '1234567890ABCDEF') 'UUID missing from config.'
Assert ((Get-EngineConfig $state) -match '/LocalISOBoot-v2/engine-0123456789abcdef0123456789abcdef/ventoy.img') 'Unique engine path missing.'
Assert ((Get-Label 'Lab-PC') -eq 'Lab-PC v2.0') 'Custom label missing version.'
Assert-Reject { Get-Label 'x";abc' }
Assert-Reject { Assert-EngineRelative '..\Windows' }
Assert-Reject { Assert-EngineRelative 'LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef\..' }
$bad=$state|ConvertTo-Json|ConvertFrom-Json; $bad.EngineUuid='00000000000000ZZ'; Assert-Reject { Assert-State $bad $p }
$bad=$state|ConvertTo-Json|ConvertFrom-Json; $bad.Label='Different v2.0'; Assert-Reject { Assert-State $bad $p }
$bad=$state|ConvertTo-Json|ConvertFrom-Json; $bad.PartitionGuid='1f9750d2-0321-4ad2-b301-075258dac262'; Assert-Reject { Assert-State $bad $p }
$dir=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-v2-fixtures-'+[guid]::NewGuid().ToString('N')); [IO.Directory]::CreateDirectory($dir)|Out-Null
$statePath=Join-Path $dir 'state.json';$cfg=Join-Path $dir 'engine.cfg';$journal=Join-Path $dir 'pending.json'
try {
    Write-JsonChecked $state $statePath; $saved=Get-Content -LiteralPath $statePath -Raw|ConvertFrom-Json;Assert ($saved.Option -eq $state.Option) 'Initial state commit wrong.'
    $new=$state|ConvertTo-Json|ConvertFrom-Json;$new.EngineUuid='ABCDEF1234567890';$new.EngineFolder='LocalISOBoot-v2\engine-abcdef0123456789abcdef0123456789';$null=Assert-State $new $p
    Write-JsonChecked ([pscustomobject]@{Kind='Move';Old=$state;New=$new}) $journal
    Write-Config $cfg $state;Assert-Config $cfg $state;Assert-Reject { Assert-Config $cfg $new }
    Write-Config $cfg $new;Write-JsonChecked $new $statePath;Assert-Config $cfg $new
    $saved=Get-Content -LiteralPath $statePath -Raw|ConvertFrom-Json;Assert ($saved.EngineUuid -eq $new.EngineUuid) 'Atomic state replacement wrong.'
    $pending=Get-Content -LiteralPath $journal -Raw|ConvertFrom-Json;Assert ($pending.Old.EngineUuid -eq $state.EngineUuid -and $pending.New.EngineUuid -eq $new.EngineUuid) 'Journal lost previous state.'
    Write-Host 'V2_FIXTURES_PASS: path, UUID, label, ownership, journal, config and state replacement; no firmware access.'
} finally {foreach($f in @($statePath,$cfg,$journal)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}; if([IO.Directory]::Exists($dir) -and [IO.Directory]::GetFileSystemEntries($dir).Length -eq 0){[IO.Directory]::Delete($dir,$false)}}

# Isolated harness: map the installed path to a fixture, stub only the private-directory
# ACL check (the test runner may be non-admin). Real file/hash and nonrecursive deletion.
$cleanupFixture=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-cleanup-fixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $cleanupFixture 'LocalISOBoot-v2'
$child=Join-Path $root 'engine-0123456789abcdef0123456789abcdef'
$image=Join-Path $child 'ventoy.img';$keep=Join-Path $root 'user.iso'
[IO.Directory]::CreateDirectory($child)|Out-Null
try {
    & {
        function Assert-PrivateDirectory([string]$Path) {
            Assert-Plain $Path
            if ($script:RejectCleanupAcl) { throw 'Fixture: untrusted ACL.' }
            if ($Path -ne $root) { throw 'Fixture: unexpected root path.' }
        }
        function Get-EnginePath($State,$Volume) { $image }
        $script:RejectCleanupAcl=$false
        [IO.File]::WriteAllText($image,'fixture payload')
        $fixtureState=[pscustomobject]@{ImageHash=(Get-FileHash -LiteralPath $image).Hash}
        [IO.File]::WriteAllText($keep,'user file')
        Remove-Image $fixtureState $null
        Assert (-not [IO.Directory]::Exists($child)) 'Owned engine folder was not removed.'
        Assert (([IO.File]::ReadAllText($keep)) -eq 'user file') 'Unrelated user file was modified.'
        Assert ([IO.Directory]::Exists($root)) 'Nonempty parent was deleted.'
        [IO.File]::Delete($keep)
        $script:RejectCleanupAcl=$true
        Remove-EmptyEngineRoot $root
        Assert ([IO.Directory]::Exists($root)) 'Untrusted root was deleted.'
        $script:RejectCleanupAcl=$false
        Remove-EmptyEngineRoot $root
        Assert (-not [IO.Directory]::Exists($root)) 'Empty orphan root was not deleted.'
        Remove-EmptyEngineRoot $root
        Assert-Reject { Remove-EmptyEngineRoot $cleanupFixture }
        [IO.Directory]::CreateDirectory($child)|Out-Null
        [IO.File]::WriteAllText($image,'fixture payload')
        Remove-Image $fixtureState $null
        Assert (-not [IO.Directory]::Exists($root)) 'Empty parent remains after normal uninstall.'
        Write-Host 'V2_CLEANUP_FIXTURES_PASS: uninstall and orphan cleanup; nonempty and untrusted roots retained.'
    }
} finally {
    foreach($f in @($image,$keep)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    foreach($d in @($child,$root,$cleanupFixture)){if([IO.Directory]::Exists($d) -and [IO.Directory]::GetFileSystemEntries($d).Length -eq 0){[IO.Directory]::Delete($d,$false)}}
}
