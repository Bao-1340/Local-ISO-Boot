[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\src\v2\installer\src\Common.ps1')
function Assert($condition,[string]$message) { if (-not $condition) { throw $message } }
function Assert-Reject([scriptblock]$body) { $ok=$false;try { & $body }catch {$ok=$true};Assert $ok 'Expected rejection.' }
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-install-fixtures-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $fixture 'LocalISOBoot-v2'
$keep=Join-Path $root 'user.iso'
$stateDir=Join-Path $fixture 'state'
$fixtureStateFile=Join-Path $stateDir 'state.json'
[IO.Directory]::CreateDirectory($fixture)|Out-Null
try {
    # Real directory enumeration, exact basename, actual owner lookup.
    # Mock only ACL write/check; no privilege or host volume required.
    & {
        $script:aclTrusted=$false; $script:aclWrites=0
        function Assert-PrivateDirectory([string]$Path) {
            Assert-Plain $Path
            if (-not $script:aclTrusted) { throw 'Fixture: untrusted ACL.' }
        }
        function Test-EngineReaderAcl([string]$Path) { $script:aclTrusted }
        function Set-EngineRootAcl([string]$Path) {
            Assert ($Path -eq $root) 'ACL write escaped fixture.'
            Assert ([IO.Directory]::GetFileSystemEntries($Path).Length -eq 0) 'ACL write on nonempty root.'
            $script:aclWrites++;$script:aclTrusted=$true
        }
        Assert ((Get-EngineRootStatus $root) -eq 'Missing') 'Missing root not recognized.'
        [IO.Directory]::CreateDirectory($root)|Out-Null
        Assert ((Get-EngineRootStatus $root) -eq 'EmptyNeedsAcl') 'Untrusted empty root not recognized.'
        Assert ($script:aclWrites -eq 0) 'Check must be read-only.'
        [IO.File]::WriteAllText($keep,'user file')
        Assert-Reject { Prepare-EngineRoot $root }
        Assert ($script:aclWrites -eq 0 -and ([IO.File]::ReadAllText($keep)) -eq 'user file') 'Nonempty untrusted root modified.'
        [IO.File]::Delete($keep)
        Prepare-EngineRoot $root
        Assert ($script:aclWrites -eq 1 -and (Get-EngineRootStatus $root) -eq 'Trusted') 'Empty root was not repaired.'
        Prepare-EngineRoot $root
        Assert ($script:aclWrites -eq 1) 'Trusted root was rewritten.'
        [IO.File]::WriteAllText($keep,'user file')
        Prepare-EngineRoot $root
        Assert ($script:aclWrites -eq 1 -and ([IO.File]::ReadAllText($keep)) -eq 'user file') 'Trusted root contents were modified.'
        [IO.File]::Delete($keep)
        Assert-Reject { Prepare-EngineRoot $fixture }
        Write-Host 'ROOT_POLICY_PASS: check read-only, empty ACL repair, nonempty rejection, idempotent, exact path.'
    }
    # Real descriptor generation, plus fresh-file failure cleanup without writing EFI.
    $acl=New-PrivateAcl
    Assert ($acl.AreAccessRulesProtected) 'New ACL still inherits permissions.'
    $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    Assert ($rules.Count -eq 2 -and @($rules|Where-Object {$_.IdentityReference.Value -notin @('S-1-5-18','S-1-5-32-544')}).Count -eq 0) 'Unexpected ACL identities.'
    $fresh=Join-Path $fixture 'new-file.bin'
    try {
        $bytes=[Text.Encoding]::ASCII.GetBytes('verified')
        Assert-Reject { Write-NewVerifiedFile $fresh $bytes { throw 'Injected verification error' } }
        Assert (-not [IO.File]::Exists($fresh)) 'Failed fresh-file write left a partial file.'
        Write-NewVerifiedFile $fresh $bytes { Assert (([IO.File]::ReadAllText($fresh)) -eq 'verified') 'Fresh verification failed.' }
        Assert-Reject { Write-NewVerifiedFile $fresh ([byte[]]@(1,2)) {} }
        Assert (([IO.File]::ReadAllText($fresh)) -eq 'verified') 'Pre-existing file was overwritten/deleted.'
        Write-Host 'NEW_FILE_PASS: native file operation, failed verification cleanup, no overwrite.'
    } finally { if ([IO.File]::Exists($fresh)) { [IO.File]::Delete($fresh) } }
    # Extract the actual transaction function, without executing the firmware script.
    $tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '..\src\v2\installer\IsoBoot.ps1'),[ref]$tokens,[ref]$errors)
    Assert (-not $errors) 'Installer syntax invalid.'
    $fn=$ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-NewInstall'},$true)
    Assert ($null -ne $fn) 'Transaction function missing.'
    . ([scriptblock]::Create($fn.Extent.Text))
    & {
        $script:StateDir=$stateDir;$script:StateFile=$fixtureStateFile
        $s=[pscustomobject]@{Option='test';Entry='Boot000A';EngineFolder='LocalISOBoot-v2\engine-0123456789abcdef0123456789abcdef';EngineGuid='g';EngineUuid='u';Hash='h';ImageHash='i'}
        $script:mode='';$script:events=New-Object 'System.Collections.Generic.List[string]'
        function Get-EngineRoot($v) { $root }
        function Prepare-EngineRoot([string]$Path) {
            $script:events.Add('ACL')
            if ($script:mode -eq 'ACL') { throw 'Injected ACL failure' }
        }
        function New-PrivateDirectory([string]$Path) { [IO.Directory]::CreateDirectory($Path)|Out-Null }
        function Assert-PrivateDirectory([string]$Path) { Assert ([IO.Directory]::Exists($Path)) 'State directory missing.' }
        function Repair-State($state,$p,$allow) {
            Assert ([IO.File]::Exists($script:StateFile)) 'Recovery state must precede mutations.'
            $script:events.Add('REPAIR')
            if ($script:mode -eq 'FOREIGN') {
                $other=Get-Content -LiteralPath $script:StateFile -Raw|ConvertFrom-Json;$other.EngineGuid='changed';Write-JsonChecked $other $script:StateFile
            }
            if ($script:mode -in @('REPAIR','ROLLBACK','FOREIGN')) { throw 'Injected repair failure.' }
        }
        function Write-Status($state,$p) { $script:events.Add('VERIFY');if ($script:mode -eq 'VERIFY') { throw 'Injected verification failure.' } }
        function Check-ExistingLegacy {}
        function Write-History($event) { $script:events.Add($event) }
        function Read-State($p) { Get-Content -LiteralPath $script:StateFile -Raw|ConvertFrom-Json }
        function Remove-VerifiedInstallation($state,$p,$event) {
            Assert ($state.EngineGuid -eq $s.EngineGuid) 'Foreign state passed to rollback.'
            $script:events.Add('ROLLBACK')
            if ($script:mode -eq 'ROLLBACK') { throw 'Injected rollback failure.' }
            [IO.File]::Delete($script:StateFile); 'fixture archive'
        }
        foreach($mode in @('ACL','REPAIR','VERIFY','ROLLBACK','FOREIGN','SUCCESS')) {
            if ([IO.File]::Exists($script:StateFile)) { [IO.File]::Delete($script:StateFile) }
            $script:mode=$mode;$script:events.Clear()
            if ($mode -eq 'SUCCESS') { Invoke-NewInstall $s $null $null }
            else { Assert-Reject { Invoke-NewInstall $s $null $null } }
            Assert ($script:events[0] -eq 'ACL') 'ACL preparation did not occur first.'
            if($mode -eq 'ACL') { Assert (-not [IO.File]::Exists($script:StateFile) -and $script:events.Count -eq 1) 'ACL failure left installation state or mutated engine.' }
            if($mode -in @('REPAIR','VERIFY')) { Assert (-not [IO.File]::Exists($script:StateFile) -and $script:events.Contains('ROLLBACK')) 'Failed installation not rolled back.' }
            if($mode -eq 'ROLLBACK') { Assert ([IO.File]::Exists($script:StateFile) -and $script:events.Contains('ROLLBACK')) 'Failed rollback lost recovery state.' }
            if($mode -eq 'FOREIGN') { Assert ([IO.File]::Exists($script:StateFile) -and -not $script:events.Contains('ROLLBACK')) 'Changed recovery state was used for rollback.' }
            if($mode -eq 'SUCCESS') { Assert ([IO.File]::Exists($script:StateFile) -and $script:events.Contains('INSTALL_VERIFIED') -and $script:events.Contains('VERIFY')) 'Successful transaction did not verify.' }
        }
        Write-Host 'INSTALL_TRANSACTION_PASS: ACL-before-state, verified commit, rollback, failed rollback recovery, foreign-state refusal.'
    }
} finally {
    foreach($f in @($keep,$fixtureStateFile)){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}}
    foreach($d in @($root,$stateDir,$fixture)){if([IO.Directory]::Exists($d) -and [IO.Directory]::GetFileSystemEntries($d).Length -eq 0){[IO.Directory]::Delete($d,$false)}}
}
