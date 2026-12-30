Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:Root = Split-Path $PSScriptRoot -Parent
$script:NewStateDir = Join-Path ($env:SystemDrive + '\') 'LocalISOBoot'
$script:LegacyStateDir = Join-Path ($env:SystemDrive + '\') 'BaoNMT_BootLocalISO_v5'
$script:StateDir = $script:NewStateDir
$script:StateFile = Join-Path $script:StateDir 'state.json'
$script:ImageTarget = Join-Path $script:StateDir 'ventoy.img'
$script:EfiPath = '\EFI\BaoNMTBootLocalISO_v5\launcher.efi'
$script:Label = 'LocalISO Boot v1.0'
$script:RelativeDir = 'EFI\BaoNMTBootLocalISO_v5'
if (-not ('IsoBoot.Firmware' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'Firmware.cs') }

# Resolve ownership only after the operation mutex is held. A legacy directory
# may be uninstalled but is never silently renamed or overwritten.
function Select-InstallDirectory {
    $newExists = Test-Path -LiteralPath $script:NewStateDir
    $oldExists = Test-Path -LiteralPath $script:LegacyStateDir
    if ($newExists -and $oldExists) { throw 'Both new and legacy data directories exist. Inspect recovery state before proceeding.' }
    $script:StateDir = if ($oldExists) { $script:LegacyStateDir } else { $script:NewStateDir }
    if (Test-Path -LiteralPath $script:StateDir) {
        $item=Get-Item -LiteralPath $script:StateDir -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Data path is not a normal directory; refusing changes.' }
    }
    $script:StateFile = Join-Path $script:StateDir 'state.json'
    $script:ImageTarget = Join-Path $script:StateDir 'ventoy.img'
}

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
    if (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue) {
        $bl = Get-BitLockerVolume -MountPoint $osDrive
        $decrypted = ([string]$bl.VolumeStatus -eq 'FullyDecrypted')
    } else {
        $bl = Get-CimInstance -Namespace 'root\CIMV2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$osDrive'"
        if (-not $bl) { throw 'Cannot verify OS volume encryption state.' }
        $conversion = Invoke-CimMethod -InputObject $bl -MethodName GetConversionStatus
        $decrypted = ($conversion.ReturnValue -eq 0 -and $conversion.ConversionStatus -eq 0)
    }
    if (-not $decrypted) { throw 'OS drive must be fully decrypted for v5; do not disable encryption just to use this experimental tool.' }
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
function Read-State($Platform) {
    if (-not (Test-Path -LiteralPath $script:StateFile)) { throw 'No local installation state. Do not guess firmware entry ownership.' }
    $s = Get-Content -LiteralPath $script:StateFile -Raw | ConvertFrom-Json
    if ($s.Schema -ne 4 -or [guid]$s.PartitionGuid -ne $Platform.PartitionGuid -or $s.Entry -notmatch '^Boot[0-9A-F]{4}$' -or $s.Hash -notmatch '^[a-fA-F0-9]{64}$' -or $s.ImageHash -notmatch '^[a-fA-F0-9]{64}$') { throw 'Invalid or foreign recovery state.' }
    # Legacy v5 states have no Version and used a fixed label. Preserve the
    # ability to verify/uninstall them using the new installer.
    $savedLabel='BaoNMT BootLocalISO v5'
    if ($null -ne $s.PSObject.Properties['Version']) {
        if ([string]$s.Version -match '^5\.0\.[0-9]{1,3}$') { $savedLabel='BaoNMT BootLocalISO v'+$s.Version }
        elseif ([string]$s.Version -match '^1\.[0-9]{1,3}(\.[0-9]{1,3})?$') { $savedLabel='LocalISO Boot v'+$s.Version }
        else { throw 'Invalid installed version.' }
    }
    $expected = [IsoBoot.Firmware]::BuildOption($savedLabel,$script:EfiPath,[uint32]$Platform.Esp.PartitionNumber,[uint64]($Platform.Esp.Offset/$Platform.Disk.LogicalSectorSize),[uint64]($Platform.Esp.Size/$Platform.Disk.LogicalSectorSize),$Platform.PartitionGuid)
    if (-not (Test-Bytes $expected ([Convert]::FromBase64String($s.Option)))) { throw 'Recovery option does not match current ESP.' }
    $s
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
