Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$script:StateDir = Join-Path $env:ProgramData 'LocalISOBoot-v2'
$script:StateFile = Join-Path $script:StateDir 'state.json'
$script:EfiPath = '\EFI\LocalISOBoot_v2\launcher.efi'
$script:RelativeDir = 'EFI\LocalISOBoot_v2'
if (-not ('IsoBoot.Firmware' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'Firmware.cs') }

function Assert-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run Windows PowerShell as Administrator.' }
}
function Get-Platform {
    Assert-Admin
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5) { throw 'Use native Windows PowerShell 5.1 (powershell.exe), not PowerShell 7.' }
    if ([IsoBoot.Firmware]::Type() -ne 2) { throw 'UEFI boot required (Legacy BIOS unsupported).' }
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'Only native x64 Windows PowerShell supported.' }
    $os = Get-CimInstance Win32_OperatingSystem
    if (([version]$os.Version).Major -ne 10 -or $os.ProductType -ne 1) { throw 'Windows 10 or 11 client required.' }
    if (Confirm-SecureBootUEFI) { throw 'Secure Boot is enabled. No firmware security settings will be changed.' }
    $osDrive = $env:SystemDrive
    $esps = @(Get-Partition | Where-Object { $_.IsSystem -and $_.GptType -eq '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}' })
    if ($esps.Count -ne 1) { throw 'Cannot uniquely identify active EFI System Partition.' }
    $esp = $esps[0]; $disk = Get-Disk -Number $esp.DiskNumber
    if ($disk.PartitionStyle -ne 'GPT' -or -not $disk.LogicalSectorSize) { throw 'Valid GPT disk required.' }
    if (($esp.Offset % $disk.LogicalSectorSize) -ne 0 -or ($esp.Size % $disk.LogicalSectorSize) -ne 0) { throw 'ESP sector alignment invalid.' }
    [IsoBoot.Firmware]::EnablePrivilege()
    $order = [IsoBoot.Firmware]::Read('BootOrder')
    $null = [IsoBoot.Firmware]::DecodeOrder($order)
    [pscustomobject]@{ Esp=$esp; Disk=$disk; BootOrder=$order; PartitionGuid=[guid]$esp.Guid; SecureBoot=$false; OSDrive=$osDrive }
}
function Get-Order { ,([IsoBoot.Firmware]::Read('BootOrder')) }
function Encode-Bytes([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes) }
function Test-Bytes([byte[]]$A,[byte[]]$B) {
    if ($null -eq $A -or $null -eq $B) { return ($null -eq $A -and $null -eq $B) }
    (Encode-Bytes $A) -ceq (Encode-Bytes $B)
}
function Set-OrderChecked([byte[]]$Old,[byte[]]$New) {
    if (-not (Test-Bytes (Get-Order) $Old)) { throw 'BootOrder changed concurrently. Stop and inspect.' }
    [IsoBoot.Firmware]::Write('BootOrder',$New)
    if (-not (Test-Bytes (Get-Order) $New)) { throw 'BootOrder verification failed; preserve recovery state.' }
}
function Get-FreeEntry([byte[]]$Order) {
    $ids = [IsoBoot.Firmware]::DecodeOrder($Order)
    foreach ($reserved in @('BootNext','BootCurrent')) {
        $raw = [IsoBoot.Firmware]::Read($reserved)
        if ($null -ne $raw) {
            if ($raw.Length -ne 2) { throw "Malformed $reserved variable." }
            $ids = @($ids) + @([BitConverter]::ToUInt16($raw,0))
        }
    }
    for ($i=0; $i -lt 65536; $i++) {
        if ($ids -contains [uint16]$i) { continue }
        $name = 'Boot{0:X4}' -f $i
        if ($null -eq [IsoBoot.Firmware]::Read($name)) { return [uint16]$i }
    }
    throw 'No free boot variable.'
}
function Use-Esp($Platform,[scriptblock]$Action) {
    $letter = $null
    $mask = [IsoBoot.Firmware]::GetLogicalDrives()
    if (!$mask) { throw 'Could not enumerate logical drives.' }
    foreach ($c in (90..68)) {
        $candidate = [char]$c
        if (!(($mask -shr ($c-65)) -band 1) -and -not (Get-PSDrive -Name $candidate -ErrorAction SilentlyContinue)) { $letter = $candidate; break }
    }
    if (-not $letter) { throw 'No unused drive letter.' }
    $mount = "${letter}:"
    $null = & mountvol.exe $mount /S
    if ($LASTEXITCODE -ne 0) { throw 'Could not temporarily mount ESP.' }
    try {
        $vol = [IsoBoot.Firmware]::InspectMountedVolume($mount)
        if ($vol.DiskNumber -ne $Platform.Esp.DiskNumber -or $vol.Offset -ne $Platform.Esp.Offset -or $vol.ExtentLength -ne $Platform.Esp.Size) { throw 'Mounted volume extent does not match detected ESP.' }
        if ($vol.FileSystem -ne 'FAT32') { throw 'Expected FAT32 EFI volume.' }
        Write-Host "Verified ESP mount $mount (disk $($vol.DiskNumber), offset $($vol.Offset), free $($vol.SizeRemaining) bytes)"
        & $Action "$mount\" $vol
    } finally {
        $null = & mountvol.exe $mount /D
        if ($LASTEXITCODE -ne 0) { Write-Warning "Could not remove temporary mount $mount; inspect manually." }
    }
}
function Assert-Payload([string]$Path,[string]$Sha256) {
    if ($Sha256 -notmatch '^[a-fA-F0-9]{64}$') { throw 'Supply a verified SHA-256 using -Sha256.' }
    $file = Get-Item -LiteralPath $Path
    if ($file.PSIsContainer -or $file.Length -lt 512 -or $file.Length -gt 64MB) { throw 'Unexpected EFI file size.' }
    Assert-OwnedFile $file.FullName $Sha256
    $b = [IO.File]::ReadAllBytes($file.FullName)
    if ($b[0] -ne 0x4d -or $b[1] -ne 0x5a) { throw 'Invalid MZ executable.' }
    $pe = [BitConverter]::ToInt32($b,60)
    if ($pe -lt 64 -or $pe -gt ($b.Length-94)) { throw 'Invalid PE header offset.' }
    if ([BitConverter]::ToUInt32($b,$pe) -ne 0x4550 -or [BitConverter]::ToUInt16($b,$pe+4) -ne 0x8664 -or [BitConverter]::ToUInt16($b,$pe+24) -ne 0x20b -or [BitConverter]::ToUInt16($b,$pe+92) -ne 10) { throw 'Expected x64 PE32+ EFI application.' }
    $file
}
function Get-StateId($State) { [Convert]::ToUInt16($State.Entry.Substring(4),16) }
function Assert-OwnedEntry($State) {
    $actual = [IsoBoot.Firmware]::Read($State.Entry)
    if ($null -ne $actual -and -not (Test-Bytes $actual ([Convert]::FromBase64String($State.Option)))) { throw 'Firmware entry differs from saved ownership; refusing changes.' }
    ,$actual
}
function Assert-OwnedPayload([string]$Path,$State) {
    Assert-OwnedFile $Path $State.Hash
}
function Assert-OwnedFile([string]$Path,[string]$ExpectedHash) {
    if (-not [IO.File]::Exists($Path)) { throw 'Installed EFI file is absent or inaccessible.' }
    $stream = [IO.File]::OpenRead($Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') } finally { $stream.Dispose(); $sha.Dispose() }
    if ($hash -ine $ExpectedHash) { throw "Installed file changed; refusing changes: $Path" }
}

function Assert-Image([string]$Path,[string]$Hash) {
    if ($Hash -notmatch '^[a-fA-F0-9]{64}$') { throw 'Missing verified Ventoy image hash.' }
    $f=Get-Item -LiteralPath $Path
    if ($f.PSIsContainer -or $f.Length -ne 101728768) { throw 'Unexpected Ventoy image length.' }
    Assert-OwnedFile $f.FullName $Hash
    $f
}

function Assert-Plain([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $item=Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point not allowed: $Path" }
    }
}
function New-PrivateAcl {
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true,$false)
    $admins=New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $acl.SetOwner($admins)
    foreach($sid in @('S-1-5-18','S-1-5-32-544')) {
        $identity=New-Object Security.Principal.SecurityIdentifier($sid)
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($identity,'FullControl','ContainerInherit,ObjectInherit','None','Allow')))
    }
    $acl
}
# Engine files are public boot assets. Read-only access lets Explorer browse without
# prompting to grant the interactive administrator a persistent FullControl ACE.
function New-EngineAcl([bool]$File=$false) {
    if ($File) { $acl=New-Object Security.AccessControl.FileSecurity }
    else { $acl=New-Object Security.AccessControl.DirectorySecurity }
    $acl.SetAccessRuleProtection($true,$false)
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    $inherit=if($File){'None'}else{'ContainerInherit,ObjectInherit'}
    foreach($sid in @('S-1-5-18','S-1-5-32-544','S-1-5-11')) {
        $rights=if($sid -eq 'S-1-5-11'){'ReadAndExecute'}else{'FullControl'}
        $identity=New-Object Security.Principal.SecurityIdentifier($sid)
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($identity,$rights,$inherit,'None','Allow')))
    }
    $acl
}
function New-EngineDirectory([string]$Path) {
    Assert-Plain $Path
    if ([IO.Directory]::Exists($Path)) { return }
    if (Test-Path -LiteralPath $Path) { throw "Path collision: $Path" }
    [IO.Directory]::CreateDirectory($Path,(New-EngineAcl))|Out-Null
}
function New-PrivateDirectory([string]$Path) {
    Assert-Plain $Path
    if ([IO.Directory]::Exists($Path)) { return }
    if (Test-Path -LiteralPath $Path) { throw "Path collision: $Path" }
    [IO.Directory]::CreateDirectory($Path,(New-PrivateAcl))|Out-Null
}
function Assert-PrivateDirectory([string]$Path) {
    Assert-Plain $Path
    if (-not [IO.Directory]::Exists($Path)) { throw "Missing protected directory: $Path" }
    $acl=Get-Acl -LiteralPath $Path
    $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    $me=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($owner -notin @('S-1-5-18','S-1-5-32-544',$me)) { throw "Untrusted directory owner: $Path" }
    $trusted=@('S-1-5-18','S-1-5-32-544')
    foreach($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $trusted -and ([int]$rule.FileSystemRights -band 0x000D0156)) { throw "Untrusted directory write permissions: $Path" }
    }
}
# Validate the named root before any installation state or firmware change.
# Existing nonempty/untrusted paths and foreign owners are never modified.
function Get-EngineRootStatus([string]$Path) {
    if ([IO.Path]::GetFileName($Path) -cne 'LocalISOBoot-v2') { throw 'Invalid engine root name.' }
    Assert-Plain $Path
    if (-not [IO.Directory]::Exists($Path)) {
        if (Test-Path -LiteralPath $Path) { throw "Engine root path is not a directory: $Path" }
        return 'Missing'
    }
    try { Assert-PrivateDirectory $Path; return 'Trusted' } catch {
        # Only the logged-in administrator, Administrators or SYSTEM may own an adopted root.
        $owner=(Get-Acl -LiteralPath $Path).GetOwner([Security.Principal.SecurityIdentifier]).Value
        $me=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ($owner -notin @('S-1-5-18','S-1-5-32-544',$me)) { throw "Untrusted engine root owner: $Path" }
        if ([IO.Directory]::GetFileSystemEntries($Path).Length -ne 0) { throw "Untrusted engine root contains files or directories: $Path" }
        return 'EmptyNeedsAcl'
    }
}
function Set-EngineRootAcl([string]$Path) { [IO.Directory]::SetAccessControl($Path,(New-EngineAcl)) }
function Prepare-EngineRoot([string]$Path) {
    $status=Get-EngineRootStatus $Path
    if ($status -eq 'Missing') {
        New-EngineDirectory $Path
        $status=Get-EngineRootStatus $Path
    }
    if ($status -eq 'EmptyNeedsAcl') {
        # Revalidate immediately before changing only this empty directory, never the drive or children.
        if ((Get-EngineRootStatus $Path) -ne 'EmptyNeedsAcl') { throw "Engine root changed during preparation: $Path" }
        Assert-Plain $Path
        if ([IO.Directory]::GetFileSystemEntries($Path).Length -ne 0) { throw "Untrusted engine root contains files or directories: $Path" }
        Set-EngineRootAcl $Path
        Assert-Plain $Path
        if ([IO.Directory]::GetFileSystemEntries($Path).Length -ne 0) { throw "Engine root changed during preparation: $Path" }
        Assert-PrivateDirectory $Path
        Write-Host "Engine root permissions repaired: $Path"
    }
    Assert-PrivateDirectory $Path
    if ([IO.Directory]::GetFileSystemEntries($Path).Length -eq 0 -and -not (Test-EngineReaderAcl $Path)) {
        Assert-Plain $Path
        if ([IO.Directory]::GetFileSystemEntries($Path).Length -ne 0) { throw "Engine root changed during preparation: $Path" }
        Set-EngineRootAcl $Path
        Assert-PrivateDirectory $Path
    }
}
function Get-EngineRoot($Volume) {
    if ($Volume.Drive -notmatch '^[A-Za-z]:$') { throw 'A drive letter is required.' }
    Join-Path ($Volume.Drive+'\') 'LocalISOBoot-v2'
}
function Get-Decrypted([string]$Drive) {
    if (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue) {
        $bl=Get-BitLockerVolume -MountPoint $Drive -ErrorAction Stop
        return ([string]$bl.VolumeStatus -eq 'FullyDecrypted')
    }
    $bl=Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$Drive'" -ErrorAction Stop
    if (-not $bl) { throw "Cannot verify encryption state: $Drive" }
    $conversion=Invoke-CimMethod -InputObject $bl -MethodName GetConversionStatus
    return ($conversion.ReturnValue -eq 0 -and $conversion.ConversionStatus -eq 0)
}
function Get-EngineVolume([string]$Drive) {
    if ($Drive -notmatch '^[A-Za-z]:$') { throw 'A drive letter is required.' }
    $Drive=$Drive.ToUpperInvariant()
    $info=New-Object IO.DriveInfo(($Drive+'\'))
    if (-not $info.IsReady -or $info.DriveType -ne 'Fixed' -or $info.DriveFormat -ne 'NTFS') { throw "Engine drive must be a fixed, ready NTFS volume: $Drive" }
    if (-not (Get-Decrypted $Drive)) { throw "Engine drive must be fully decrypted: $Drive" }
    $parts=@(Get-Partition -DriveLetter $Drive[0])
    if ($parts.Count -ne 1) { throw 'Cannot uniquely resolve engine partition.' }
    $part=$parts[0]; $disk=Get-Disk -Number $part.DiskNumber
    if ($disk.PartitionStyle -ne 'GPT' -or [guid]$part.Guid -eq [guid]::Empty -or $disk.BusType -in @('USB','SD','MMC')) { throw 'Engine drive must be on a supported internal GPT disk.' }
    $extent=[IsoBoot.Firmware]::InspectMountedVolume($Drive)
    if ($extent.DiskNumber -ne $part.DiskNumber -or $extent.Offset -ne $part.Offset -or $extent.ExtentLength -ne $part.Size -or $extent.FileSystem -ne 'NTFS') { throw 'Engine volume extent mismatch.' }
    $uuid=[IsoBoot.Firmware]::NtfsUuid($Drive)
    if ($uuid -notmatch '^[0-9A-F]{16}$' -or $uuid -eq '0000000000000000') { throw 'Invalid NTFS UUID.' }
    [pscustomobject]@{Drive=$Drive;Guid=([guid]$part.Guid).ToString();Uuid=$uuid;Free=$info.AvailableFreeSpace}
}
function Resolve-EngineVolume($State) {
    $parts=@(Get-Partition | Where-Object { $_.Guid -and ([guid]$_.Guid -eq [guid]$State.EngineGuid) })
    if ($parts.Count -ne 1 -or -not $parts[0].DriveLetter) { throw 'Engine GPT partition absent, ambiguous, or missing its Windows drive letter.' }
    $volume=Get-EngineVolume ($parts[0].DriveLetter+':')
    if ($volume.Uuid -cne $State.EngineUuid) { throw 'Engine partition NTFS UUID changed.' }
    $volume
}
function Assert-EngineRelative([string]$Relative) {
    if ($Relative -cnotmatch '^LocalISOBoot-v2\\engine-[0-9a-f]{32}$') { throw 'Invalid engine folder identity.' }
}
function Get-EngineAclInfo([string]$Path) {
    Assert-Plain $Path
    $acl=Get-Acl -LiteralPath $Path
    $owner=$acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    $me=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($owner -notin @('S-1-5-18','S-1-5-32-544',$me)) { throw "Untrusted engine object owner: $Path" }
    $drift=$false; $reader=$false
    foreach($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne 'Allow') { continue }
        $sid=$rule.IdentityReference.Value
        if ($sid -eq 'S-1-5-11' -and (([int]$rule.FileSystemRights -band 0x200A9) -eq 0x200A9)) { $reader=$true }
        if ($sid -notin @('S-1-5-18','S-1-5-32-544') -and ([int]$rule.FileSystemRights -band 0x000D0156)) {
            if ($sid -ne $me) { throw "Untrusted engine object write permissions: $Path" }
            $drift=$true
        }
    }
    [pscustomobject]@{Drift=$drift;Reader=$reader}
}
function Set-EngineFileAcl([string]$Path) { [IO.File]::SetAccessControl($Path,(New-EngineAcl $true)) }
function Test-EngineReaderAcl([string]$Path) { (Get-EngineAclInfo $Path).Reader }
function Assert-EngineFileAcl([string]$Path) {
    if ([IO.File]::Exists($Path)) {
        $info=Get-EngineAclInfo $Path
        if ($info.Drift) { throw "Untrusted engine file write permissions: $Path" }
    }
}
# An explicit mutating action may recover a known installation after Explorer
# added the current user's ACE. Never adopt arbitrary contents or another user's grant.
function Get-EngineLinkCount([string]$Path) { [IsoBoot.Firmware]::FileLinkCount($Path) }
function Repair-EngineAccess($State,$Volume) {
    Assert-EngineRelative $State.EngineFolder
    $root=Get-EngineRoot $Volume
    $folder=Join-Path ($Volume.Drive+'\') $State.EngineFolder
    $image=Join-Path $folder 'ventoy.img'
    Assert-Plain $root; Assert-Plain $folder; Assert-Plain $image
    if (-not [IO.Directory]::Exists($folder)) {
        if (Test-Path -LiteralPath $folder) { throw "Engine folder path is not a directory: $folder" }
        # Partial installation: repair only an empty root; otherwise leave data untouched.
        if ([IO.Directory]::Exists($root) -and [IO.Directory]::GetFileSystemEntries($root).Length -eq 0) { Prepare-EngineRoot $root }
        return
    }
    $ri=Get-EngineAclInfo $root; $fi=Get-EngineAclInfo $folder
    $ii=$null;if ([IO.File]::Exists($image)) { $ii=Get-EngineAclInfo $image }
    $needs=$ri.Drift -or $fi.Drift -or ($null -ne $ii -and $ii.Drift)
    $readMissing=(-not $ri.Reader) -or (-not $fi.Reader) -or ($null -ne $ii -and -not $ii.Reader)
    if (-not $needs -and -not $readMissing) { return }
    # Inheritance changes must never propagate into another engine or user folder.
    $other=@([IO.Directory]::GetFileSystemEntries($root)|Where-Object { $_ -ine $folder })
    $extra=@([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $image -or [IO.Directory]::Exists($_) })
    if ($other.Count -or $extra.Count) {
        if ($needs) { throw "Engine permission repair refused: unexpected files or directories in $root" }
        # Older already-secure trees with other files remain usable; do not change their ACLs.
        return
    }
    if ([IO.File]::Exists($image)) { if ((Get-EngineLinkCount $image) -ne 1) { throw "Engine image is not a single-link file: $image" }; Assert-OwnedFile $image $State.ImageHash }
    # Apply only to validated, named engine objects. Image inherits the corrected
    # directory permissions in normal installations; do not modify other paths.
    Assert-Plain $root; Assert-Plain $folder; Assert-Plain $image
    if (@([IO.Directory]::GetFileSystemEntries($root)|Where-Object { $_ -ine $folder }).Count -or @([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $image -or [IO.Directory]::Exists($_) }).Count) { throw "Engine tree changed during permission repair: $root" }
    Set-EngineRootAcl $root
    Assert-Plain $folder; Assert-Plain $image
    if (@([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $image -or [IO.Directory]::Exists($_) }).Count) { throw "Engine tree changed during permission repair: $root" }
    Set-EngineRootAcl $folder
    if ([IO.File]::Exists($image)) {
        $after=Get-EngineAclInfo $image
        if ($after.Drift -or -not $after.Reader) {
            # Explicit file ACEs are not inherited from the directory.
            # Refuse hardlinks before an ACL update to avoid changing another name.
            if ((Get-EngineLinkCount $image) -ne 1) { throw "Engine image is not a single-link file: $image" }
            Assert-OwnedFile $image $State.ImageHash
            Set-EngineFileAcl $image
        }
        Assert-OwnedFile $image $State.ImageHash
        Assert-EngineFileAcl $image
    }
    Assert-PrivateDirectory $root; Assert-PrivateDirectory $folder
    Write-Host "Engine access restored: $root"
}
function Get-EnginePath($State,$Volume) {
    Assert-EngineRelative $State.EngineFolder
    $parent=Get-EngineRoot $Volume
    $folder=Join-Path ($Volume.Drive+'\') $State.EngineFolder
    Assert-Plain $parent; Assert-Plain $folder
    if ([IO.Directory]::Exists($folder)) { Assert-PrivateDirectory $parent; Assert-PrivateDirectory $folder }
    $file=Join-Path $folder 'ventoy.img'; Assert-Plain $file; Assert-EngineFileAcl $file
    $file
}
function Get-EngineConfig($State) {
    Assert-EngineRelative $State.EngineFolder
    if ($State.EngineUuid -cnotmatch '^[0-9A-F]{16}$') { throw 'Invalid engine UUID.' }
    $path='/'+($State.EngineFolder.Replace('\','/'))+'/ventoy.img'
    "set bao_path=`"$path`";`nset bao_uuid=`"$($State.EngineUuid)`";`n"
}
function Get-Label([string]$Name) {
    if ([string]::IsNullOrWhiteSpace($Name)) { $Name='LocalISO Boot' }
    if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39}$') { throw 'Boot name must be 1-40 ASCII letters, digits, spaces, dots, underscores or hyphens.' }
    "$Name v2.0"
}
function New-Option($Platform,[string]$Label) {
    ,([IsoBoot.Firmware]::BuildOption($Label,$script:EfiPath,[uint32]$Platform.Esp.PartitionNumber,[uint64]($Platform.Esp.Offset/$Platform.Disk.LogicalSectorSize),[uint64]($Platform.Esp.Size/$Platform.Disk.LogicalSectorSize),$Platform.PartitionGuid))
}
function Assert-State($State,$Platform) {
    if ($State.Schema -ne 5 -or $State.Version -ne '2.0' -or [guid]$State.PartitionGuid -ne $Platform.PartitionGuid -or [guid]$State.EngineGuid -eq [guid]::Empty -or $State.Entry -cnotmatch '^Boot[0-9A-F]{4}$' -or $State.Hash -notmatch '^[A-Fa-f0-9]{64}$' -or $State.ImageHash -notmatch '^[A-Fa-f0-9]{64}$' -or $State.Label -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39} v2\.0$') { throw 'Invalid or foreign v2 state.' }
    $null=Get-EngineConfig $State
    if (-not (Test-Bytes (New-Option $Platform $State.Label) ([Convert]::FromBase64String($State.Option)))) { throw 'Stored UEFI option does not match active ESP.' }
    $State
}
function Read-State($Platform) {
    Assert-PrivateDirectory $script:StateDir; Assert-Plain $script:StateFile
    if (-not [IO.File]::Exists($script:StateFile)) { throw 'LocalISO Boot v2 not installed (state absent).' }
    Assert-State (Get-Content -LiteralPath $script:StateFile -Raw | ConvertFrom-Json) $Platform
}
function Write-JsonChecked($Value,[string]$Path) {
    Assert-Plain $Path
    $temp=$Path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    [IO.File]::WriteAllText($temp,($Value|ConvertTo-Json -Depth 8),[Text.Encoding]::UTF8)
    if ([IO.File]::Exists($Path)) {
        $backup=$Path+'.'+[guid]::NewGuid().ToString('N')+'.previous'
        [IO.File]::Replace($temp,$Path,$backup)
        if (-not [IO.File]::Exists($Path)) { throw 'State replacement did not complete.' }
        [IO.File]::Delete($backup)
    } else { [IO.File]::Move($temp,$Path) }
}
function Write-NewVerifiedFile([string]$Path,[byte[]]$Bytes,[scriptblock]$Verify) {
    Assert-Plain $Path
    $created=$false
    try {
        $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $created=$true
        try { $stream.Write($Bytes,0,$Bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        & $Verify
    } catch {
        $failure=$_
        if ($created) {
            try { Assert-Plain $Path; if ([IO.File]::Exists($Path)) { [IO.File]::Delete($Path) } }
            catch { Write-Warning "Incomplete newly created file retained: $Path ($($_.Exception.Message))" }
        }
        throw $failure
    }
}
function Write-Config([string]$Path,$State) {
    $text=Get-EngineConfig $State
    [IO.File]::WriteAllText($Path,$text,[Text.Encoding]::ASCII)
    if ([IO.File]::ReadAllText($Path) -cne $text) { throw 'EFI engine configuration verification failed.' }
}
function Assert-Config([string]$Path,$State) {
    if (-not [IO.File]::Exists($Path) -or [IO.File]::ReadAllText($Path) -cne (Get-EngineConfig $State)) { throw 'EFI engine configuration absent or changed.' }
}
function Assert-EspDirectory([string]$Dir) {
    Assert-Plain $Dir
    if ([IO.Directory]::Exists($Dir)) {
        $unexpected=@([IO.Directory]::GetFileSystemEntries($Dir)|Where-Object { [IO.Path]::GetFileName($_) -notin @('launcher.efi','engine.cfg') -or [IO.Directory]::Exists($_) })
        if ($unexpected.Count) { throw 'Unexpected EFI directory contents; refusing changes.' }
    }
}
function Ensure-Image($State,$Volume,[string]$Source) {
    Repair-EngineAccess $State $Volume
    Prepare-EngineRoot (Get-EngineRoot $Volume)
    $path=Get-EnginePath $State $Volume
    if ([IO.File]::Exists($path)) { Assert-OwnedFile $path $State.ImageHash; return }
    if ($Volume.Free -lt (101728768+16MB)) { throw 'Engine drive requires at least 113 MiB free.' }
    $folder=Split-Path -Parent $path; $parent=Split-Path -Parent $folder
    Assert-PrivateDirectory $parent
    New-EngineDirectory $folder; Assert-PrivateDirectory $folder
    $stage=Join-Path $folder 'ventoy.stage'; Assert-Plain $stage
    $files=@([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $stage -or [IO.Directory]::Exists($_) })
    if ($files.Count) { throw 'Unexpected engine folder contents; refusing overwrite.' }
    if ([IO.File]::Exists($stage)) {
        # This exact staging name is reserved within the protected per-install directory.
        try { Assert-OwnedFile $stage $State.ImageHash }
        catch { if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) } }
        if ([IO.File]::Exists($stage)) { [IO.File]::Move($stage,$path); Repair-EngineAccess $State $Volume; return }
    }
    try { [IO.File]::Copy($Source,$stage,$false); Assert-OwnedFile $stage $State.ImageHash; [IO.File]::Move($stage,$path) }
    finally { if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) } }
    Assert-OwnedFile $path $State.ImageHash
    Repair-EngineAccess $State $Volume
}
# The parent can be shared by multiple engine copies or contain user files.
# Never recurse; Directory.Delete(false) also refuses entries created between enumeration and deletion.
function Remove-EmptyEngineRoot([string]$Path) {
    if ([IO.Path]::GetFileName($Path) -cne 'LocalISOBoot-v2') { throw 'Invalid engine root name.' }
    try {
        Assert-Plain $Path
        if (-not [IO.Directory]::Exists($Path)) {
            if (Test-Path -LiteralPath $Path) { Write-Warning "Engine root retained: $Path (not a directory)." }
            else { Write-Host "Engine root absent: $Path" }
            return
        }
        Assert-PrivateDirectory $Path
        if ([IO.Directory]::GetFileSystemEntries($Path).Length -ne 0) {
            Write-Warning "Engine root retained: $Path (contains other files or directories)."
            return
        }
        [IO.Directory]::Delete($Path,$false)
        Write-Host "Engine root removed: $Path"
    } catch { Write-Warning "Engine root retained: $Path ($($_.Exception.Message))" }
}
function Remove-Image($State,$Volume) {
    $path=Get-EnginePath $State $Volume; $folder=Split-Path -Parent $path
    if ([IO.Directory]::Exists($folder)) {
        $extra=@([IO.Directory]::GetFileSystemEntries($folder)|Where-Object { $_ -ine $path -or [IO.Directory]::Exists($_) })
        if ($extra.Count) { throw 'Unexpected files in engine directory; refusing removal.' }
        if ([IO.File]::Exists($path)) { Assert-OwnedFile $path $State.ImageHash; [IO.File]::Delete($path) }
        [IO.Directory]::Delete($folder,$false)
    }
    # The path was resolved by GPT partition GUID and NTFS UUID; delete only its empty protected parent.
    Remove-EmptyEngineRoot (Split-Path -Parent $folder)
}
function Write-History([string]$Event) {
    try { if ([IO.Directory]::Exists($script:StateDir)) {
        Assert-PrivateDirectory $script:StateDir
        $path=Join-Path $script:StateDir 'history.tsv'; Assert-Plain $path
        [IO.File]::AppendAllText($path,([DateTime]::UtcNow.ToString('o')+"`t"+$Event+"`r`n"),[Text.Encoding]::UTF8)
    } } catch { Write-Warning "History log could not be saved: $($_.Exception.Message)" }
}
