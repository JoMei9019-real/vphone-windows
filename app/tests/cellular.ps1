# Test the production control client and separate worker runspace against
# the local vphoned fixture in test_cellular.py. Needs no GUI or device.
param([int]$Port)
$ErrorActionPreference = 'Stop'
$app = Split-Path $PSScriptRoot -Parent
foreach ($file in Get-ChildItem $app -Filter '*.ps1') {
    $problems = $null
    $parsed = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$problems)
    if ($problems.Count) { throw "$file failed to parse: $problems" }
    if ($file.Name -eq 'vphone-ctl.ps1') { $ctl = $parsed }
}
$iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
foreach ($node in $ctl.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$false)) {
    if ($node.Name -in 'Format-VphonedError','Invoke-VphonedHttp','Invoke-Vphoned') {
        . ([scriptblock]::Create($node.Extent.Text))
        $iss.Commands.Add([Management.Automation.Runspaces.SessionStateFunctionEntry]::new($node.Name,(Get-Item ('function:' + $node.Name)).Definition))
    }
}
. (Join-Path $app 'vphone-cellular.ps1')
foreach ($name in 'Get-VPhoneCellular','Set-VPhoneCellular') {
    $iss.Commands.Add([Management.Automation.Runspaces.SessionStateFunctionEntry]::new($name,(Get-Item "function:$name").Definition))
}
$iss.Variables.Add([Management.Automation.Runspaces.SessionStateVariableEntry]::new('Port',$Port,''))
$iss.Variables.Add([Management.Automation.Runspaces.SessionStateVariableEntry]::new('ErrorActionPreference','Stop',''))
$pool = [Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool($iss)
$pool.Open()
function Test-Worker($command,$values) {
    $ps1 = [PowerShell]::Create()
    $ps1.RunspacePool = $pool
    try {
        [void]$ps1.AddCommand($command)
        foreach ($arg in $values) { [void]$ps1.AddArgument($arg) }
        $r = $ps1.EndInvoke($ps1.BeginInvoke())
        if ($ps1.HadErrors) { throw ($ps1.Streams.Error | Out-String) }
        if ($r.Count -ne 1) { throw 'Expected one result' }
        $r[0]
    } finally { $ps1.Dispose() }
}
function Expect-Failure($call,$pattern) {
    try { & $call; throw 'Unexpected success' }
    catch { if ($_ -notmatch $pattern) { throw } }
}
try {
    $get = 'Get-VPhoneCellular'
    $set = 'Set-VPhoneCellular'
    $a = Test-Worker $get
    $p = @{ enabled=$true; carrier1='Vodafone.de'; line1='nr'; line1_enabled=$true; carrier2='Carrier 2'; line2='off'; line2_enabled=$false; data_line=1; voice_line=1 }
    $b = Test-Worker $set @($a, $p)
    if ($b.carrier1 -ne 'Vodafone.de' -or $b.line1 -ne 'nr') { throw 'Wrong Vodafone profile' }
    Expect-Failure { Test-Worker $set @($a, $p) } 'phone changed'
    $p.carrier2 = 'Telekom.de'; $p.line2 = 'nrnsa'; $p.line2_enabled = $true; $p.data_line = 2
    $c = Test-Worker $set @($b, $p)
    $d = $c.psobject.Copy(); $d.carrier2 = 'Old label'
    Expect-Failure { Test-Worker $set @($d, $p) } 'phone changed'
    $p.line2_enabled = $false
    Expect-Failure { Test-Worker $set @($c, $p) } 'active SIM'
    $p.data_line = 1; $p.line1 = 'lte'
    $e = Test-Worker $set @($c, $p)
    $p.carrier1 = ' '
    Expect-Failure { Test-Worker $set @($e, $p) } 'carrier name'
    $p.carrier1 = 'o2-de'; $p.line1 = '6g'
    Expect-Failure { Test-Worker $set @($e, $p) } 'Invalid SIM'
    $p.line1 = 'wcdma'
    $g = Test-Worker $set @($e, $p)
    $p.line1 = 'off'; $p.line2 = 'off'; $p.line1_enabled = $false; $p.data_line=0; $p.voice_line=0
    $h = Test-Worker $set @($g, $p)
    $p.enabled = $false
    $null = Test-Worker $set @($h, $p)
    Expect-Failure { Test-Worker $get } 'provider is unavailable'
    Expect-Failure { Test-Worker $get } 'predates Cellular'
    'Cellular worker and RPC checks passed'
} finally { $pool.Close(); $pool.Dispose() }
