[CmdletBinding()]
param(
    [Parameter(Mandatory=$true,Position=0)][ValidateSet('Probe','Check','Status','Install','Upgrade','Repair','Uninstall','Move','Rename','BootNext','Backup','Restore','Diagnostics','History','SelfTest')][string]$Action,
    [string]$Payload,[string]$Sha256,[string]$Image,[string]$ImageSha256,
    [string]$EngineDrive,[string]$BootName,[switch]$Apply,[switch]$SkipCarrierExtraction
)
$ErrorActionPreference='Stop'
if ($SkipCarrierExtraction -and $Action -notin @('Probe','Check','Status','Diagnostics','History')) { throw 'Carrier extraction is required for this operation.' }
$entryRoot=$PSScriptRoot
if ([string]::IsNullOrWhiteSpace($entryRoot)) { $entryRoot=[IO.Path]::GetDirectoryName($MyInvocation.MyCommand.Path) }
if (-not $Payload) { $Payload=Join-Path $entryRoot 'payload\grubfmx64.efi' }
if (-not $Image) { $Image=Join-Path $entryRoot 'payload\ventoy.img' }
. (Join-Path $entryRoot 'src\Common.ps1')
if (-not $EngineDrive) { $EngineDrive=$env:SystemDrive }
$journal=Join-Path $script:StateDir 'pending.json'
function Get-InstalledPaths($state,$p) {
    $v=Resolve-EngineVolume $state
    $path=Get-EnginePath $state $v
    [pscustomobject]@{Volume=$v;Path=$path}
}
function Assert-EmbeddedState($state) {
    if ($state.Hash -ine $Sha256 -or $state.ImageHash -ine $ImageSha256) { throw 'Installed engine revision differs; use matching installer.' }
}
function Write-Status($state,$p) {
    $actual=Assert-OwnedEntry $state; $id=Get-StateId $state
    $listed=([IsoBoot.Firmware]::DecodeOrder((Get-Order))) -contains $id
    $location=Get-InstalledPaths $state $p
    Assert-OwnedFile $location.Path $state.ImageHash
    Use-Esp $p { param($root,$vol) $dir=Join-Path $root $script:RelativeDir; Assert-EspDirectory $dir; Assert-OwnedPayload (Join-Path $dir 'launcher.efi') $state; Assert-Config (Join-Path $dir 'engine.cfg') $state }
    Write-Host "Engine: $($location.Path) | GPT GUID: $($state.EngineGuid) | NTFS UUID: $($state.EngineUuid)"
    Write-Host "Managed entry: $($state.Entry); present=$($null -ne $actual); in BootOrder=$listed; F12 label: $($state.Label)"
    if ($null -eq $actual -or -not $listed) { throw 'Entry incomplete; run Repair.' }
    Write-Host 'STATUS=HEALTHY; installed image, EFI launcher, config and firmware entry verified.'
}
# V3 read-only startup probe. Independent of selected installation drive.
function Write-InstallProbe($p) {
    Assert-Plain $script:StateDir
    if ((Test-Path -LiteralPath $script:StateDir) -and -not [IO.Directory]::Exists($script:StateDir)) { throw 'Invalid state directory.' }
    if ([IO.Directory]::Exists($script:StateDir)) { Assert-PrivateDirectory $script:StateDir }
    Assert-Plain $script:StateFile
    Assert-Plain $journal
    if (Test-Path -LiteralPath $journal) { throw 'Interrupted transaction detected. Run Repair first; both engine copies are retained.' }
    if (Test-Path -LiteralPath $script:StateFile) {
        $state=Read-State $p; Assert-EmbeddedState $state; Write-Status $state $p
    } else {
        Use-Esp $p { param($root,$vol)
            if (Test-Path -LiteralPath (Join-Path $root $script:RelativeDir)) { throw 'Unmanaged v2 EFI path already exists. Run Check EFI.' }
            Write-Host "EFI free bytes: $($vol.SizeRemaining)"
        }
        Write-Host 'STATUS=ABSENT; no managed state or EFI path.'
    }
}
function Repair-State($state,$p,[bool]$allowConfigRepair) {
    Assert-EmbeddedState $state
    $actual=Assert-OwnedEntry $state
    $volume=Resolve-EngineVolume $state
    Ensure-Image $state $volume $Image
    Use-Esp $p {
        param($root,$vol)
        $dir=Join-Path $root $script:RelativeDir; $loader=Join-Path $dir 'launcher.efi'; $cfg=Join-Path $dir 'engine.cfg'
        Assert-EspDirectory $dir
        if ([IO.File]::Exists($loader)) { Assert-OwnedPayload $loader $state }
        else {
            if ($vol.SizeRemaining -lt ((Get-Item -LiteralPath $Payload).Length+4MB)) { throw 'Insufficient ESP free space for repair.' }
            [IO.Directory]::CreateDirectory($dir)|Out-Null
            Write-NewVerifiedFile $loader ([IO.File]::ReadAllBytes($Payload)) { Assert-OwnedPayload $loader $state }
        }
        if (-not [IO.File]::Exists($cfg)) {
            Write-NewVerifiedFile $cfg ([Text.Encoding]::ASCII.GetBytes((Get-EngineConfig $state))) { Assert-Config $cfg $state }
        } elseif (-not $allowConfigRepair) { Assert-Config $cfg $state }
        else { Write-Config $cfg $state }
    }
    $option=[Convert]::FromBase64String($state.Option)
    if ($null -eq $actual) {
        if ($null -ne [IsoBoot.Firmware]::Read($state.Entry)) { throw 'Entry allocated concurrently.' }
        [IsoBoot.Firmware]::Write($state.Entry,$option)
    }
    if (-not (Test-Bytes ([IsoBoot.Firmware]::Read($state.Entry)) $option)) { throw 'Entry write did not verify.' }
    $order=Get-Order; $id=Get-StateId $state; $ids=[IsoBoot.Firmware]::DecodeOrder($order)
    if ($ids -notcontains $id) { Set-OrderChecked $order ([IsoBoot.Firmware]::EncodeOrder([uint16[]](@($ids)+@($id)))) }
    Write-Host 'Repair verified; Windows Boot Manager and other boot entries preserved.'
}
function Remove-VerifiedInstallation($state,$p,[string]$event) {
        $actual=Assert-OwnedEntry $state
        foreach($reserved in @('BootCurrent','BootNext')) { $raw=[IsoBoot.Firmware]::Read($reserved); if ($null -ne $raw -and ($raw.Length -ne 2 -or [BitConverter]::ToUInt16($raw,0) -eq (Get-StateId $state))) { throw "Unsafe $reserved; boot Windows normally first." } }
        Repair-EngineAccess $state (Resolve-EngineVolume $state)
        $loc=Get-InstalledPaths $state $p
        Use-Esp $p {
            param($root,$vol)
            $dir=Join-Path $root $script:RelativeDir; $loader=Join-Path $dir 'launcher.efi'; $cfg=Join-Path $dir 'engine.cfg'; Assert-EspDirectory $dir
            if ([IO.File]::Exists($loader)) { Assert-OwnedPayload $loader $state }
            if ([IO.File]::Exists($cfg)) { Assert-Config $cfg $state }
            if ([IO.File]::Exists($loc.Path)) { Assert-OwnedFile $loc.Path $state.ImageHash }
            $folder=Split-Path -Parent $loc.Path
            if ([IO.Directory]::Exists($folder) -and @([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $loc.Path -or [IO.Directory]::Exists($_) }).Count) { throw 'Unexpected engine files.' }
            $order=Get-Order; $id=Get-StateId $state; $ids=[IsoBoot.Firmware]::DecodeOrder($order)
            if ($ids -contains $id -and $null -eq $actual) { throw "BootOrder contains an entry with no verified firmware option; preserving recovery state." }
            if ($ids -contains $id) { Set-OrderChecked $order ([IsoBoot.Firmware]::EncodeOrder([uint16[]]@($ids|Where-Object {$_ -ne $id}))) }
            $expected=[IsoBoot.Firmware]::EncodeOrder([uint16[]]@($ids|Where-Object {$_ -ne $id}))
            if (-not (Test-Bytes (Get-Order) $expected)) { throw 'BootOrder changed; refusing deletion.' }
            [IsoBoot.Firmware]::DeleteOwnedBootOption($state.Entry,([Convert]::FromBase64String($state.Option)))
            if (-not (Test-Bytes (Get-Order) $expected)) { throw 'BootOrder changed; retaining recovery files.' }
            if ([IO.File]::Exists($cfg)) { [IO.File]::Delete($cfg) }; if ([IO.File]::Exists($loader)) { [IO.File]::Delete($loader) }; if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir,$false) }
            Remove-Image $state $loc.Volume
        }
    Write-History $event
    $archive=Join-Path $env:ProgramData ('LocalISOBoot-v2-removed-'+[guid]::NewGuid().ToString('N'))
    # Same-volume, nonrecursive rename of the verified private state directory.
    Assert-PrivateDirectory $script:StateDir; Assert-Plain $archive
    [IO.Directory]::Move($script:StateDir,$archive)
    $archive
}
function Invoke-NewInstall($state,$p,$v) {
        # ACL/path failure must happen before committing state. No EFI writes have occurred.
        Prepare-EngineRoot (Get-EngineRoot $v)
        New-PrivateDirectory $script:StateDir; Assert-PrivateDirectory $script:StateDir
        try {
            Write-JsonChecked $state $script:StateFile
            Repair-State $state $p $false
            Write-Status $state $p
            Check-ExistingLegacy; Write-History 'INSTALL_VERIFIED'
        } catch {
            $failure=$_
            if ([IO.File]::Exists($script:StateFile)) {
                try {
                    $saved=Read-State $p
                    if ($saved.Option -cne $state.Option -or $saved.Entry -cne $state.Entry -or $saved.EngineFolder -cne $state.EngineFolder -or $saved.EngineGuid -ne $state.EngineGuid -or $saved.EngineUuid -ne $state.EngineUuid -or $saved.Hash -ne $state.Hash -or $saved.ImageHash -ne $state.ImageHash) { throw 'Install recovery state changed.' }
                    $archive=Remove-VerifiedInstallation $saved $p 'INSTALL_ROLLED_BACK'
                    Write-Host "INSTALL_ROLLBACK_OK: Recovery state archived at $archive"
                } catch { Write-Warning "INSTALL_ROLLBACK_INCOMPLETE: Recovery state retained. Run Repair or Uninstall. $($_.Exception.Message)" }
            } else { Remove-EmptyEngineRoot (Get-EngineRoot $v) }
            throw $failure
        }
}
function New-InstallState($p,$volume,[string]$label) {
    $id=Get-FreeEntry $p.BootOrder
    [pscustomobject]@{Schema=5;Version='2.0';PartitionGuid=$p.PartitionGuid.ToString();Entry=('Boot{0:X4}' -f $id);Label=$label;Option=(Encode-Bytes (New-Option $p $label));OriginalBootOrder=(Encode-Bytes $p.BootOrder);Hash=$Sha256.ToUpperInvariant();ImageHash=$ImageSha256.ToUpperInvariant();EngineGuid=$volume.Guid;EngineUuid=$volume.Uuid;EngineFolder=('LocalISOBoot-v2\engine-'+[guid]::NewGuid().ToString('N'));CreatedUtc=[DateTime]::UtcNow.ToString('o')}
}
function Get-BackupState($p) {
    $backups=Join-Path $script:StateDir 'backups'; Assert-PrivateDirectory $backups
    $latest=Get-ChildItem -LiteralPath $backups -Directory|Sort-Object Name -Descending|Select-Object -First 1
    if (-not $latest) { throw 'No recovery backup found.' }
    Assert-PrivateDirectory $latest.FullName
    $backupStatePath=Join-Path $latest.FullName 'state.json'; Assert-Plain $backupStatePath
    $saved=Assert-State (Get-Content -LiteralPath $backupStatePath -Raw|ConvertFrom-Json) $p
    Assert-EmbeddedState $saved
    Assert-OwnedFile (Join-Path $latest.FullName 'launcher.efi') $saved.Hash
    Assert-Config (Join-Path $latest.FullName 'engine.cfg') $saved
    $saved
}
function Check-ExistingLegacy {
    foreach($folder in @('LocalISOBoot','BaoNMT_BootLocalISO_v5')) {
        $path=Join-Path ($env:SystemDrive+'\') ($folder+'\state.json')
        if ([IO.File]::Exists($path)) { Write-Host "Legacy v1/v5 state detected at $path; retained as rollback. Remove later with its matching installer after testing v2." }
    }
}
function Report-Diagnostics {
    Write-Host "Windows $([Environment]::OSVersion.Version); native architecture $env:PROCESSOR_ARCHITECTURE"
    try { Write-Host "Firmware type: $([IsoBoot.Firmware]::Type()) (2=UEFI)" } catch { Write-Warning $_.Exception.Message }
    try { Write-Host "SecureBoot: $(Confirm-SecureBootUEFI)" } catch { Write-Warning $_.Exception.Message }
    foreach($d in [IO.DriveInfo]::GetDrives()) {
        if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
        try { $v=Get-EngineVolume $d.Name.Substring(0,2); Write-Host "Drive $($v.Drive) NTFS GPT decrypted, free $($v.Free), UUID=$($v.Uuid) [eligible]" }
        catch { Write-Warning "Drive $($d.Name) not eligible: $($_.Exception.Message)" }
    }
}
if ($Action -eq 'SelfTest') {
    $null=Assert-Payload $Payload $Sha256; $null=Assert-Image $Image $ImageSha256
    $sample=[pscustomobject]@{EngineFolder='LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef';EngineUuid='1234567890ABCDEF'}
    $expected="set bao_path=`"/LocalISOBoot-v2/engine-0123456789abcdef0123456789abcdef/ventoy.img`";`nset bao_uuid=`"1234567890ABCDEF`";`n"
    if ((Get-EngineConfig $sample) -cne $expected -or (Get-Label 'Lab') -ne 'Lab v2.0') { throw 'Config self-test failed.' }
    foreach($bad in @('..\Windows','LocalISOBoot-v2\engine-abc','C:\Windows','LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef\..')) { $rejected=$false; try { Assert-EngineRelative $bad } catch { $rejected=$true }; if (-not $rejected) { throw 'Unsafe relative path accepted.' } }
    $fake=[pscustomobject]@{Esp=[pscustomobject]@{PartitionNumber=1;Offset=1048576;Size=104857600};Disk=[pscustomobject]@{LogicalSectorSize=512};PartitionGuid=[guid]'59e40300-1254-4dce-9ea2-9f5ec7c05872'}
    $bytes=New-Option $fake 'Lab v2.0'; if ($bytes.Length -lt 60) { throw 'EFI option self-test failed.' }
    Write-Host 'BACKEND_SELF_TEST_PASS: EFI launcher, carrier, UUID config, path validation and EFI option format verified; no firmware access.'; return
}
$mutex=New-Object Threading.Mutex($false,'Global\IsoBootManager-v1'); $locked=$false
try {
    $locked=$mutex.WaitOne(0); if (-not $locked) { throw 'Another LocalISO Boot operation is running.' }
    Assert-Admin
    if ($Action -eq 'Diagnostics') { Report-Diagnostics }
    if ($Action -eq 'History') {
        if ([IO.Directory]::Exists($script:StateDir)) { Assert-PrivateDirectory $script:StateDir; $history=Join-Path $script:StateDir 'history.tsv'; Assert-Plain $history; if ([IO.File]::Exists($history)) { Get-Content -LiteralPath $history -Tail 100 } }
        Write-Host 'History records Windows-side boot requests, not actual ISO boot success.'; return
    }
    $p=Get-Platform
    $p|Select-Object OSDrive,SecureBoot,PartitionGuid,@{n='Disk';e={$_.Disk.Number}},@{n='ESPBytes';e={$_.Esp.Size}}|Format-List
    Write-Host ('BootOrder: '+(([IsoBoot.Firmware]::DecodeOrder($p.BootOrder)|ForEach-Object {'Boot{0:X4}' -f $_}) -join ', '))
    if ([IO.Directory]::Exists($script:StateDir)) { Assert-PrivateDirectory $script:StateDir }
    $null=Assert-Payload $Payload $Sha256
    if (-not $SkipCarrierExtraction) { $null=Assert-Image $Image $ImageSha256 } elseif ($ImageSha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid embedded carrier SHA-256.' }
    if ([IO.File]::Exists($journal) -and $Action -ne 'Repair') { throw 'Interrupted transaction detected. Run Repair first; both engine copies are retained.' }
    if ($Action -eq 'Probe') { Write-InstallProbe $p; return }
    if ($Action -in @('Check','Diagnostics')) {
        if ([IO.File]::Exists($script:StateFile)) { $state=Read-State $p; Assert-EmbeddedState $state; Write-Status $state $p }
        else {
            $v=Get-EngineVolume $EngineDrive
            if ($v.Free -lt (101728768+16MB)) { throw 'Insufficient engine storage.' }
            $rootStatus=Get-EngineRootStatus (Get-EngineRoot $v)
            if ($rootStatus -eq 'EmptyNeedsAcl') { Write-Host 'Engine root permissions will be repaired during installation.' }
            Use-Esp $p { param($root,$vol) if (Test-Path -LiteralPath (Join-Path $root $script:RelativeDir)) { throw 'Unmanaged v2 EFI path already exists.' }; if ($vol.SizeRemaining -lt ((Get-Item -LiteralPath $Payload).Length+4MB)) { throw 'Insufficient ESP free space.' }; Write-Host "EFI free bytes: $($vol.SizeRemaining)" }
            Check-ExistingLegacy
            Write-Host "STATUS=READY; preflight passed for $($v.Drive), no persistent changes."
        }
        return
    }
    if ($Action -in @('Install','Upgrade')) {
        if ([IO.File]::Exists($script:StateFile)) {
            $state=Read-State $p; Assert-EmbeddedState $state
            try { Write-Status $state $p } catch { throw "Incomplete installation detected. Run Repair or Uninstall. Detail: $($_.Exception.Message)" }
            if ($Action -eq 'Install') { throw 'v2 already installed. Use Repair or Move.' }
            Write-Host 'The installed release is already v2.0.'; return
        }
        if (-not $Apply) { Write-Host 'Dry run; installation requires -Apply.'; return }
        $v=Get-EngineVolume $EngineDrive; if ($v.Free -lt (101728768+16MB)) { throw 'Insufficient engine storage.' }
        $state=New-InstallState $p $v (Get-Label $BootName); $null=Assert-State $state $p
        Use-Esp $p { param($root,$vol) if (Test-Path -LiteralPath (Join-Path $root $script:RelativeDir)) { throw 'Unmanaged EFI path already exists.' }; if ($vol.SizeRemaining -lt ((Get-Item -LiteralPath $Payload).Length+4MB)) { throw 'Insufficient ESP free space.' } }
        Invoke-NewInstall $state $p $v
        Write-Host 'Installed v2.0. Existing v1 boot entry, if any, remains available for rollback.'; return
    }
    # Older installers left an empty protected root after a successful uninstall.
    # With no state, only check the explicitly selected eligible drive; never infer EFI ownership.
    if ($Action -eq 'Uninstall' -and -not [IO.File]::Exists($script:StateFile)) {
        if (-not $Apply) { Write-Host 'Dry run: empty engine root cleanup requires -Apply.'; return }
        $v=Get-EngineVolume $EngineDrive
        Write-Host 'CLEANUP_ONLY: No active installation state. No firmware entries changed.'
        $root=Get-EngineRoot $v
        if ([IO.Directory]::Exists($root)) {
            try { if ((Get-EngineRootStatus $root) -eq 'EmptyNeedsAcl') { Prepare-EngineRoot $root } }
            catch { Write-Warning "Engine root retained: $root ($($_.Exception.Message))" }
        }
        Remove-EmptyEngineRoot $root
        return
    }
    if ($Action -eq 'Restore' -and -not [IO.File]::Exists($script:StateFile)) {
        if (-not $Apply) { Write-Host 'Dry run: restore from private backup requires -Apply.'; return }
        $state=Get-BackupState $p; $null=Assert-OwnedEntry $state
        $loc=Get-InstalledPaths $state $p
        if ([IO.File]::Exists($loc.Path)) { Assert-OwnedFile $loc.Path $state.ImageHash }
        Use-Esp $p { param($root,$vol) $dir=Join-Path $root $script:RelativeDir; Assert-EspDirectory $dir; $loader=Join-Path $dir 'launcher.efi'; $cfg=Join-Path $dir 'engine.cfg'; if ([IO.File]::Exists($loader)) { Assert-OwnedPayload $loader $state }; if ([IO.File]::Exists($cfg)) { Assert-Config $cfg $state } }
        Write-JsonChecked $state $script:StateFile; Repair-State $state $p $true; Write-History 'RESTORE_STATE_VERIFIED'; return
    }
    $state=Read-State $p; Assert-EmbeddedState $state
    if ($Action -eq 'Status') { Write-Status $state $p; return }
    if (-not $Apply) { Write-Host "Dry run: $Action requires -Apply."; return }
    if ($Action -eq 'Repair') {
        if ([IO.File]::Exists($journal)) {
            Assert-Plain $journal; $j=Get-Content -LiteralPath $journal -Raw|ConvertFrom-Json
            $old=Assert-State $j.Old $p; $new=Assert-State $j.New $p
            if ($old.Entry -ne $new.Entry -or $state.Entry -ne $old.Entry -or $j.Kind -notin @('Move','Rename')) { throw 'Invalid pending transaction.' }
            $active=Encode-Bytes (New-Option $p $state.Label)
            if ($state.Option -ne $active -or $state.EngineFolder -notin @($old.EngineFolder,$new.EngineFolder)) { throw 'State does not match transaction.' }
            $now=[IsoBoot.Firmware]::Read($state.Entry)
            if ($null -ne $now -and (Encode-Bytes $now) -notin @($old.Option,$new.Option)) { throw 'Firmware ownership mismatch during recovery.' }
            if ($null -ne $now -and (Encode-Bytes $now) -ne $state.Option) { [IsoBoot.Firmware]::Write($state.Entry,([Convert]::FromBase64String($state.Option))) }
            Repair-State $state $p $true
            [IO.File]::Delete($journal); Write-Warning 'Interrupted operation resolved to committed state. Any extra verified engine copy is retained for manual review.'
        } else { Repair-State $state $p $true }
        Write-Status $state $p; Write-History 'REPAIR_VERIFIED'; return
    }
    if ($Action -eq 'Restore') {
        $saved=Get-BackupState $p
        if ($saved.Option -ne $state.Option -or $saved.EngineFolder -ne $state.EngineFolder -or $saved.EngineGuid -ne $state.EngineGuid -or $saved.Hash -ne $state.Hash -or $saved.ImageHash -ne $state.ImageHash) { throw 'Latest backup differs from current state; no rollback of unrelated settings.' }
        Repair-State $state $p $true; Write-History 'RESTORE_VERIFIED'; return
    }
    $null=Assert-OwnedEntry $state
    if ($Action -eq 'Uninstall') {
        $archive=Remove-VerifiedInstallation $state $p 'UNINSTALL_VERIFIED'
        Write-Host "Uninstalled. Backup/state retained at $archive. Other entries unchanged."; return
    }
    if ($Action -eq 'Move') { Repair-EngineAccess $state (Resolve-EngineVolume $state) }
    Write-Status $state $p
    if ($Action -eq 'BootNext') {
        $id=Get-StateId $state; $want=[BitConverter]::GetBytes([uint16]$id); $next=[IsoBoot.Firmware]::Read('BootNext')
        if ($null -ne $next -and -not (Test-Bytes $next $want)) { throw 'Another BootNext request exists; refusing overwrite.' }
        if (-not (Test-Bytes ([IsoBoot.Firmware]::Read('BootNext')) $next)) { throw 'BootNext changed concurrently.' }
        $null=Assert-OwnedEntry $state
        if ($null -eq $next) { [IsoBoot.Firmware]::Write('BootNext',$want) }
        if (-not (Test-Bytes ([IsoBoot.Firmware]::Read('BootNext')) $want)) { throw 'BootNext verification failed.' }
        Write-History ('BOOT_REQUEST '+$state.Entry); Write-Host 'BootNext verified. Next restart enters LocalISO Boot only once.'; return
    }
    if ($Action -eq 'Backup') {
        $backups=Join-Path $script:StateDir 'backups'; New-PrivateDirectory $backups; Assert-PrivateDirectory $backups
        $dir=Join-Path $backups ((Get-Date).ToString('yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N')); New-PrivateDirectory $dir
        Write-JsonChecked $state (Join-Path $dir 'state.json')
        Use-Esp $p { param($root,$vol) $efi=Join-Path $root $script:RelativeDir; [IO.File]::Copy((Join-Path $efi 'launcher.efi'),(Join-Path $dir 'launcher.efi')); [IO.File]::Copy((Join-Path $efi 'engine.cfg'),(Join-Path $dir 'engine.cfg')) }
        Assert-OwnedFile (Join-Path $dir 'launcher.efi') $state.Hash; Assert-Config (Join-Path $dir 'engine.cfg') $state
        Write-History 'BACKUP_VERIFIED'; Write-Host "Backup verified: $dir (engine recoverable from embedded image; no unrelated EFI files copied)."; return
    }
    if ($Action -eq 'Move' -or $Action -eq 'Rename') {
        $new=$state|ConvertTo-Json -Depth 8|ConvertFrom-Json
        $oldLoc=Get-InstalledPaths $state $p
        if ($Action -eq 'Move') {
            $v=Get-EngineVolume $EngineDrive
            if ($v.Guid -eq $state.EngineGuid) { Write-Host 'Engine already on selected drive.'; return }
            if ($v.Free -lt (101728768+16MB)) { throw 'Insufficient engine storage.' }
            Prepare-EngineRoot (Get-EngineRoot $v)
            $new.EngineGuid=$v.Guid; $new.EngineUuid=$v.Uuid; $new.EngineFolder='LocalISOBoot-v2\engine-'+[guid]::NewGuid().ToString('N')
        } else { $new.Label=Get-Label $BootName; $new.Option=Encode-Bytes (New-Option $p $new.Label); if ($new.Option -eq $state.Option) { Write-Host 'Boot label unchanged.'; return } }
        $null=Assert-State $new $p
        Write-JsonChecked ([pscustomobject]@{Kind=$Action;Old=$state;New=$new}) $journal
        if ($Action -eq 'Move') {
            Ensure-Image $new $v $oldLoc.Path
            Use-Esp $p { param($root,$vol) $cfg=Join-Path (Join-Path $root $script:RelativeDir) 'engine.cfg'; Assert-Config $cfg $state; Write-Config $cfg $new }
        } else {
            $null=Assert-OwnedEntry $state; [IsoBoot.Firmware]::Write($state.Entry,([Convert]::FromBase64String($new.Option)))
            $null=Assert-OwnedEntry $new
        }
        Write-JsonChecked $new $script:StateFile
        Write-Status $new $p
        if ($Action -eq 'Move') { Remove-Image $state $oldLoc.Volume }
        [IO.File]::Delete($journal); Write-History ($Action.ToUpperInvariant()+'_VERIFIED'); return
    }
} catch { Write-Host ('ERROR: '+$_.Exception.Message) -ForegroundColor Red; throw }
finally { if ($locked) { $mutex.ReleaseMutex() }; $mutex.Dispose() }
