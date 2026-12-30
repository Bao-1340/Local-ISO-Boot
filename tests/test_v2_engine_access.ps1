[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\v2\installer\src\Common.ps1')
function Assert($condition,[string]$message) { if (-not $condition) { throw $message } }
function Assert-Reject([scriptblock]$body) { $ok=$false;try { & $body }catch {$ok=$true};Assert $ok 'Expected rejection.' }
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-access-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $fixture 'LocalISOBoot-v2'
$relative='LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef'
$folder=Join-Path $fixture $relative
$image=Join-Path $folder 'ventoy.img'
$other=Join-Path $root 'user.iso'
$link=Join-Path $fixture 'other-name.img'
[IO.Directory]::CreateDirectory($folder)|Out-Null
[IO.File]::WriteAllText($image,'fixture payload')
$state=[pscustomobject]@{EngineFolder=$relative;ImageHash=(Get-FileHash -LiteralPath $image).Hash}
$volume=[pscustomobject]@{Drive=$fixture}
try {
    # Real Windows ACL descriptor and real NTFS link-count metadata.
    $dirAcl=New-EngineAcl; $fileAcl=New-EngineAcl $true
    foreach($acl in @($dirAcl,$fileAcl)) {
        $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
        Assert ($rules.Count -eq 3 -and $acl.AreAccessRulesProtected) 'Engine ACL must have exactly three protected identities.'
        $auth=@($rules|Where-Object {$_.IdentityReference.Value -eq 'S-1-5-11'})
        Assert ($auth.Count -eq 1 -and (([int]$auth[0].FileSystemRights -band 0x000D0156) -eq 0) -and (([int]$auth[0].FileSystemRights -band 0x200A9) -eq 0x200A9)) 'Reader has unsafe rights or cannot browse.'
    }
    Assert ([IsoBoot.Firmware]::FileLinkCount($image) -eq 1) 'Native link count failed.'
    & {
        # Mock ACL reads/writes only. Use the real policy, paths, file tree, SHA256 and native hardlink checks.
        $me=[Security.Principal.WindowsIdentity]::GetCurrent().User
        $foreign=New-Object Security.Principal.SecurityIdentifier('S-1-5-32-545')
        $script:aclMap=@{};$script:writes=New-Object 'System.Collections.Generic.List[string]'
        function Get-EngineRoot($Volume) { $root }
        function Get-Acl([string]$LiteralPath) { $script:aclMap[$LiteralPath] }
        function Set-EngineRootAcl([string]$Path) {
            Assert ($Path -in @($root,$folder)) 'Unexpected directory ACL mutation.'
            $script:writes.Add($Path);$script:aclMap[$Path]=New-EngineAcl
        }
        function Set-EngineFileAcl([string]$Path) {
            Assert ($Path -eq $image) 'Unexpected file ACL mutation.'
            $script:writes.Add($Path);$script:aclMap[$Path]=New-EngineAcl $true
        }
        function Set-FixtureDrift($sid) {
            $script:writes.Clear()
            foreach($path in @($root,$folder,$image)) {
                $isFile=$path -eq $image
                $acl=New-EngineAcl $isFile
                $inherit=if($isFile){'None'}else{'ContainerInherit,ObjectInherit'}
                $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid,'FullControl',$inherit,'None','Allow')))
                $script:aclMap[$path]=$acl
            }
        }
        Set-FixtureDrift $me
        Assert ((Get-EngineAclInfo $root).Drift) 'Interactive-user grant not detected.'
        Assert-Reject { Assert-PrivateDirectory $root }
        [IO.File]::WriteAllText($other,'unrelated')
        Assert-Reject { Repair-EngineAccess $state $volume }
        Assert ($script:writes.Count -eq 0 -and ([IO.File]::ReadAllText($other)) -eq 'unrelated') 'Unexpected data allowed ACL repair.'
        [IO.File]::Delete($other)
        $wrong=$state|ConvertTo-Json|ConvertFrom-Json;$wrong.ImageHash=('0'*64)
        Assert-Reject { Repair-EngineAccess $wrong $volume }
        Assert ($script:writes.Count -eq 0) 'Hash mismatch allowed ACL repair.'
        Set-FixtureDrift $foreign
        Assert-Reject { Repair-EngineAccess $state $volume }
        Assert ($script:writes.Count -eq 0) 'Foreign write grant allowed ACL repair.'
        Set-FixtureDrift $me
        $script:fixtureLinkOverride=0
        function Get-EngineLinkCount([string]$Path) { if($script:fixtureLinkOverride){return $script:fixtureLinkOverride}; [IsoBoot.Firmware]::FileLinkCount($Path) }
        try { New-Item -ItemType HardLink -Path $link -Target $image -ErrorAction Stop | Out-Null }
        catch { Write-Host 'Native hardlink creation unavailable; inject multi-link count for policy test.'; $script:fixtureLinkOverride=2 }
        Assert ((Get-EngineLinkCount $image) -eq 2) 'Hardlink not detected.'
        Assert-Reject { Repair-EngineAccess $state $volume }
        Assert ($script:writes.Count -eq 0) 'Hardlinked image allowed ACL repair.'
        if([IO.File]::Exists($link)){[IO.File]::Delete($link)}
        $script:fixtureLinkOverride=0
        Repair-EngineAccess $state $volume
        Assert ($script:writes.Count -eq 3) 'Known engine ACL repair did not normalize all objects.'
        Assert (-not (Get-EngineAclInfo $root).Drift -and -not (Get-EngineAclInfo $folder).Drift -and -not (Get-EngineAclInfo $image).Drift) 'Write drift remained.'
        Assert ((Get-FileHash -LiteralPath $image).Hash -eq $state.ImageHash) 'Engine bytes changed.'
        Repair-EngineAccess $state $volume
        Assert ($script:writes.Count -eq 3) 'Repeated repair should not make ACL writes.'
        Write-Host 'ENGINE_ACCESS_PASS: reader-only ACE, current-user drift, foreign grant/hash/extra content/hardlink refusal, exact ACL repair, idempotence.'
    }
} finally {
    foreach($f in @($link,$other,$image)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    foreach($d in @($folder,$root,$fixture)){if([IO.Directory]::Exists($d) -and [IO.Directory]::GetFileSystemEntries($d).Length -eq 0){[IO.Directory]::Delete($d,$false)}}
}
