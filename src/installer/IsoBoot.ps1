[CmdletBinding()]
param(
    [Parameter(Mandatory=$true,Position=0)][ValidateSet('Check','Install','Status','Repair','Uninstall','SelfTest')][string]$Action,
    [string]$Payload,
    [string]$Sha256,
    [string]$Image,
    [string]$ImageSha256,
    [switch]$Apply,
    [switch]$ExperimentalVmOnly
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 can evaluate param defaults before PSScriptRoot is populated
# when launched via powershell.exe -File. Resolve paths only after parameter binding.
$entryRoot = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($entryRoot)) { $entryRoot = [IO.Path]::GetDirectoryName($MyInvocation.MyCommand.Path) }
if ([string]::IsNullOrWhiteSpace($entryRoot)) { throw 'Cannot resolve script directory.' }
if ([string]::IsNullOrWhiteSpace($Payload)) { $Payload = [IO.Path]::Combine($entryRoot,'payload\grubfmx64.efi') }
if ([string]::IsNullOrWhiteSpace($Image)) { $Image = [IO.Path]::Combine($entryRoot,'payload\ventoy.img') }
. ([IO.Path]::Combine($entryRoot,'src\Common.ps1'))
if ($Action -eq 'SelfTest') {
    # Safe launcher smoke test: no platform discovery, ESP mount, or firmware API calls.
    $null = Assert-Payload $Payload $Sha256
    $null = Assert-Image $Image $ImageSha256
    Write-Host 'BACKEND_SELF_TEST_PASS: EFI launcher and Ventoy image verified; no firmware access.'
    return
}
$mutex = New-Object Threading.Mutex($false,'Global\IsoBootManager-v1')
$locked = $false
try {
    $locked = $mutex.WaitOne(0)
    if (-not $locked) { throw 'Another IsoBoot operation is running.' }
    Select-InstallDirectory
    $p = Get-Platform
    $ids = [IsoBoot.Firmware]::DecodeOrder($p.BootOrder)
    $p | Select-Object OSDrive, SecureBoot, PartitionGuid, @{n='Disk';e={$_.Disk.Number}}, @{n='ESPBytes';e={$_.Esp.Size}} | Format-List
    Write-Host ('BootOrder: ' + (($ids | ForEach-Object { 'Boot{0:X4}' -f $_ }) -join ', '))
    if ($Action -eq 'Check') {
        $file=Assert-Payload $Payload $Sha256; $img=Assert-Image $Image $ImageSha256
        $drive=New-Object IO.DriveInfo(($p.OSDrive+'\'))
        if($drive.DriveFormat -ne 'NTFS'){throw 'Windows volume must be NTFS for this build.'}
        Write-Host "Windows volume $($p.OSDrive) free bytes: $($drive.AvailableFreeSpace); image requires $($img.Length) bytes."
        if(-not (Test-Path -LiteralPath $script:StateFile) -and $drive.AvailableFreeSpace -lt ($img.Length+16MB)){throw 'Insufficient free Windows volume space.'}
        Use-Esp $p {
            param($root,$volume)
            $needed=$file.Length+4MB
            Write-Host "Required ESP free space for new installation: $needed bytes (includes 4 MiB reserve)."
            if (-not (Test-Path -LiteralPath $script:StateFile)) {
                if([IO.Directory]::Exists([IO.Path]::Combine($root,$script:RelativeDir))){throw 'Unmanaged destination already exists.'}
                if ($volume.SizeRemaining -lt $needed) { throw 'Insufficient free EFI partition space; no resize or install attempted.' }
            }
        }
        Write-Host 'Preflight passed. No ESP files or firmware entries changed.'; return
    }

    if ($Action -eq 'Install') {
        if (-not $ExperimentalVmOnly) { throw 'Installation modifies the EFI System Partition and UEFI firmware. Back up first; pass -ExperimentalVmOnly to acknowledge.' }
        $file = Assert-Payload $Payload $Sha256
        $img = Assert-Image $Image $ImageSha256
        $drive=New-Object IO.DriveInfo(($p.OSDrive+'\'))
        if($drive.DriveFormat -ne 'NTFS' -or $drive.AvailableFreeSpace -lt ($img.Length+16MB)){throw 'Windows volume must be NTFS with enough free space.'}
        if (Test-Path -LiteralPath $script:StateDir) { throw 'Existing installation detected. Uninstall it before installing version 1.0.' }
        $id = Get-FreeEntry $p.BootOrder; $name = 'Boot{0:X4}' -f $id
        $option = [IsoBoot.Firmware]::BuildOption($script:Label,$script:EfiPath,[uint32]$p.Esp.PartitionNumber,[uint64]($p.Esp.Offset/$p.Disk.LogicalSectorSize),[uint64]($p.Esp.Size/$p.Disk.LogicalSectorSize),$p.PartitionGuid)
        Write-Host "Plan: copy EFI launcher to $script:RelativeDir and Ventoy to $script:ImageTarget, create $name and append to BootOrder. Windows entry stays in place."
        if (-not $Apply) { Write-Host 'Dry run only. Use -Apply after creating a recovery backup.'; return }
        Use-Esp $p {
            param($root,$volume)
            $dir = [IO.Path]::Combine($root,$script:RelativeDir); $target = [IO.Path]::Combine($dir,'launcher.efi'); $imageTarget=$script:ImageTarget
            if ([IO.Directory]::Exists($dir) -or [IO.File]::Exists($dir)) { throw 'Managed EFI directory already exists; refusing to overwrite.' }
            if ($volume.SizeRemaining -lt ($file.Length + 4MB)) { throw 'Insufficient free ESP space (4 MiB safety margin required).' }
            if (-not (Test-Bytes (Get-Order) $p.BootOrder) -or $null -ne [IsoBoot.Firmware]::Read($name)) { throw 'Firmware changed during preparation.' }
            $state = [ordered]@{ Schema=4; Version='1.0'; PartitionGuid=$p.PartitionGuid.ToString(); Entry=$name; Option=(Encode-Bytes $option); OriginalBootOrder=(Encode-Bytes $p.BootOrder); Hash=$Sha256.ToUpperInvariant(); ImageHash=$ImageSha256.ToUpperInvariant(); CreatedUtc=[DateTime]::UtcNow.ToString('o') }
            # Recovery record is written before ESP or firmware modifications.
            $acl = New-Object Security.AccessControl.DirectorySecurity
            $acl.SetAccessRuleProtection($true,$false)
            foreach ($sid in @('S-1-5-18','S-1-5-32-544')) {
                $identity = New-Object Security.Principal.SecurityIdentifier($sid)
                $rule = New-Object Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')
                $acl.AddAccessRule($rule)
            }
            [IO.Directory]::CreateDirectory($script:StateDir,$acl) | Out-Null
            $state | ConvertTo-Json | Set-Content -LiteralPath $script:StateFile -Encoding UTF8
            [IO.Directory]::CreateDirectory($dir) | Out-Null
            [IO.File]::Copy($file.FullName,$target,$false)
            Assert-OwnedPayload $target ([pscustomobject]$state)
            [IO.File]::Copy($img.FullName,$imageTarget,$false)
            Assert-OwnedFile $imageTarget $state.ImageHash
            Write-Host 'Verified installed EFI launcher and Ventoy image SHA-256.'
            if ($null -ne [IsoBoot.Firmware]::Read($name)) { throw 'Firmware entry was allocated concurrently.' }
            [IsoBoot.Firmware]::Write($name,$option)
            if (-not (Test-Bytes ([IsoBoot.Firmware]::Read($name)) $option)) { throw 'Created boot entry did not verify.' }
            $new = [IsoBoot.Firmware]::EncodeOrder([uint16[]](@($ids)+@($id)))
            Set-OrderChecked $p.BootOrder $new
        }
        Write-Host 'Installed and verified. Reboot, select LocalISO Boot v1.0, then browse ISO files in Ventoy.'
        return
    }

    $state = Read-State $p; $id = Get-StateId $state
    $actual = Assert-OwnedEntry $state
    $listed = $ids -contains $id
    Write-Host "Managed entry: $($state.Entry); present=$($null -ne $actual); in BootOrder=$listed"
    $labelBytes=[Convert]::FromBase64String($state.Option)
    $end=6
    while($end+1 -lt $labelBytes.Length -and ($labelBytes[$end] -ne 0 -or $labelBytes[$end+1] -ne 0)){ $end+=2 }
    if($end+1 -ge $labelBytes.Length){ throw 'Invalid stored EFI option label.' }
    Write-Host ("F12 label: " + [Text.Encoding]::Unicode.GetString($labelBytes,6,$end-6))
    if ($Action -eq 'Status') {
        Use-Esp $p { param($root,$volume) $dir=[IO.Path]::Combine($root,$script:RelativeDir); Assert-OwnedPayload ([IO.Path]::Combine($dir,'launcher.efi')) $state; Assert-OwnedFile $script:ImageTarget $state.ImageHash; Write-Host 'EFI launcher and NTFS Ventoy image hashes verified.' }
        if ($null -eq $actual -or -not $listed) { Write-Warning 'Entry incomplete: inspect or run Repair.' }
        return
    }
    if (-not $Apply) { Write-Host "Dry run: $Action $($state.Entry) only. Pass -Apply to proceed."; return }
    if ($Action -eq 'Repair') {
        Use-Esp $p { param($root,$volume) $dir=[IO.Path]::Combine($root,$script:RelativeDir); Assert-OwnedPayload ([IO.Path]::Combine($dir,'launcher.efi')) $state; Assert-OwnedFile $script:ImageTarget $state.ImageHash }
        $option = [Convert]::FromBase64String($state.Option)
        if ($null -eq $actual) {
            if ($listed) { throw 'Dangling BootOrder reference; inspect manually.' }
            if ($null -ne [IsoBoot.Firmware]::Read($state.Entry)) { throw 'Entry allocated concurrently.' }
            [IsoBoot.Firmware]::Write($state.Entry,$option)
        }
        if (-not (Test-Bytes ([IsoBoot.Firmware]::Read($state.Entry)) $option)) { throw 'Firmware entry verification failed.' }
        if (-not $listed) { Set-OrderChecked $p.BootOrder ([IsoBoot.Firmware]::EncodeOrder([uint16[]](@($ids)+@($id)))) }
        Write-Host 'Managed entry verified.'; return
    }
    if ($Action -eq 'Uninstall') {
        Use-Esp $p {
            param($root,$volume)
            $dir = [IO.Path]::Combine($root,$script:RelativeDir); $target = [IO.Path]::Combine($dir,'launcher.efi'); $imageTarget = $script:ImageTarget
            if ([IO.Directory]::Exists($dir)) {
                $unexpected = @([IO.Directory]::GetFileSystemEntries($dir) | Where-Object { [IO.Path]::GetFileName($_) -ne 'launcher.efi' -or [IO.Directory]::Exists($_) })
                if ($unexpected.Count) { throw 'Unexpected files in v5 EFI directory; refusing removal.' }
                if ([IO.File]::Exists($target)) { Assert-OwnedPayload $target $state }
            }
            if ([IO.File]::Exists($imageTarget)) { Assert-OwnedFile $imageTarget $state.ImageHash }
            $unexpectedData=@([IO.Directory]::GetFileSystemEntries($script:StateDir) | Where-Object { [IO.Path]::GetFileName($_) -notin @('state.json','ventoy.img') -or [IO.Directory]::Exists($_) })
            if($unexpectedData.Count){throw 'Unexpected files in v5 data directory; refusing removal.'}
            foreach ($reserved in @('BootCurrent','BootNext')) {
                $value = [IsoBoot.Firmware]::Read($reserved)
                if ($null -ne $value) {
                    if ($value.Length -ne 2) { throw "Malformed $reserved." }
                    if ([BitConverter]::ToUInt16($value,0) -eq $id) { throw "Managed option is $reserved; boot Windows directly before uninstall." }
                }
            }
            # Do not restore old BootOrder wholesale; preserve changes made by other OS/tools.
            if ($listed) { Set-OrderChecked $p.BootOrder ([IsoBoot.Firmware]::EncodeOrder([uint16[]]@($ids | Where-Object { $_ -ne $id }))) }
            $expectedOrder = [IsoBoot.Firmware]::EncodeOrder([uint16[]]@($ids | Where-Object { $_ -ne $id }))
            if (-not (Test-Bytes (Get-Order) $expectedOrder)) { throw 'BootOrder changed concurrently; refusing firmware deletion.' }
            $owned = Assert-OwnedEntry $state
            if ($null -ne $owned) {
                Write-Host "Deleting owned firmware entry $($state.Entry) using its existing EFI attributes."
                [IsoBoot.Firmware]::DeleteOwnedBootOption($state.Entry,([Convert]::FromBase64String($state.Option)))
            }
            if ($null -ne [IsoBoot.Firmware]::Read($state.Entry)) { throw 'Firmware deletion failed.' }
            if (-not (Test-Bytes (Get-Order) $expectedOrder)) { throw 'BootOrder unexpectedly changed; preserving files and recovery state.' }
            Write-Host 'Owned firmware entry removed and remaining BootOrder verified.' 
            if ([IO.File]::Exists($target)) { [IO.File]::Delete($target) }
            if ([IO.File]::Exists($imageTarget)) { [IO.File]::Delete($imageTarget) }
            if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir,$false) }
        }
        # Retain backup outside the ESP for manual recovery/audit.
        $archive = Join-Path $env:ProgramData ('LocalISOBoot-removed-' + [guid]::NewGuid().ToString('N'))
        Move-Item -LiteralPath $script:StateDir -Destination $archive
        Write-Host "Uninstalled. Recovery record archived at $archive."
    }
} catch {
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    if (Test-Path -LiteralPath $script:StateFile) { Write-Warning "Keep recovery state at $script:StateFile; run Status before further changes." }
    throw
} finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
