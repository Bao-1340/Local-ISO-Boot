$ErrorActionPreference='Stop'
# Extract the exact startup probe; no live firmware access.
$path=Join-Path $PSScriptRoot '..\src\v3\installer\IsoBoot.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
$def=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Write-InstallProbe'},$true)
if(!$def){throw 'Probe function missing'}
. ([scriptblock]::Create($def.Extent.Text))
$fixture=Join-Path ([IO.Path]::GetTempPath()) ('LocalISO-v3-probe-'+[guid]::NewGuid().ToString('N'))
$script:StateDir=Join-Path $fixture 'state';$script:StateFile=Join-Path $script:StateDir 'state.json'
$script:RelativeDir='EFI\LocalISOBoot_v2';$journal=Join-Path $script:StateDir 'pending.json'
$esp=Join-Path $fixture 'esp';$managed=Join-Path $esp $script:RelativeDir
[IO.Directory]::CreateDirectory($esp)|Out-Null
function Assert($ok,$msg){if(!$ok){throw $msg}}
function Reject([scriptblock]$test){$caught=$false;try{& $test}catch{$caught=$true};Assert $caught 'Expected refusal'}
function Assert-Plain($path){}
function Assert-PrivateDirectory($path){}
function Use-Esp($p,[scriptblock]$action){& $action $esp ([pscustomobject]@{SizeRemaining=40MB})}
function Read-State($p){if(!(Test-Path -LiteralPath $script:StateFile -PathType Leaf)){throw 'Invalid state'};[pscustomobject]@{Valid=$true}}
function Assert-EmbeddedState($state){if(!$state.Valid){throw 'Invalid state'}}
function Write-Status($state,$p){Write-Host 'STATUS=HEALTHY; verified fixture'}
try{
  $r=Write-InstallProbe @{} 6>&1|Out-String
  Assert ($r -match 'STATUS=ABSENT') 'Clean absence not reported'
  Assert (!(Test-Path -LiteralPath $script:StateDir)) 'Probe wrote state'
  [IO.Directory]::CreateDirectory($managed)|Out-Null
  Reject {Write-InstallProbe @{}}
  [IO.Directory]::Delete($managed,$false)
  [IO.Directory]::CreateDirectory($script:StateDir)|Out-Null
  [IO.File]::WriteAllText($journal,'fixture incomplete')
  Reject {Write-InstallProbe @{}}
  [IO.File]::Delete($journal)
  [IO.Directory]::CreateDirectory($journal)|Out-Null
  Reject {Write-InstallProbe @{}}
  [IO.Directory]::Delete($journal,$false)
  [IO.File]::WriteAllText($script:StateFile,'fixture')
  $r=Write-InstallProbe @{} 6>&1|Out-String
  Assert ($r -match 'STATUS=HEALTHY') 'Existing state not verified'
  [IO.File]::Delete($script:StateFile)
  [IO.Directory]::CreateDirectory($script:StateFile)|Out-Null
  Reject {Write-InstallProbe @{}}
  [IO.Directory]::Delete($script:StateFile,$false)
  [IO.Directory]::Delete($script:StateDir,$false)
  [IO.File]::WriteAllText($script:StateDir,'fixture conflict')
  Reject {Write-InstallProbe @{}}
  [IO.File]::Delete($script:StateDir)
  Write-Host 'V3_PROBE_PASS: absence, verified state, orphan EFI, pending transaction and invalid paths; no firmware writes.'
} finally {
  if([IO.File]::Exists($script:StateFile)){[IO.File]::Delete($script:StateFile)}
  if([IO.File]::Exists($journal)){[IO.File]::Delete($journal)}
  if([IO.Directory]::Exists($script:StateFile)){[IO.Directory]::Delete($script:StateFile,$false)}
  if([IO.Directory]::Exists($journal)){[IO.Directory]::Delete($journal,$false)}
  if([IO.File]::Exists($script:StateDir)){[IO.File]::Delete($script:StateDir)}
  if([IO.Directory]::Exists($script:StateDir)){[IO.Directory]::Delete($script:StateDir,$false)}
  if([IO.Directory]::Exists($managed)){[IO.Directory]::Delete($managed,$false)}
  $efi=Join-Path $esp 'EFI';if([IO.Directory]::Exists($efi)){[IO.Directory]::Delete($efi,$false)}
  [IO.Directory]::Delete($esp,$false);[IO.Directory]::Delete($fixture,$false)
}
