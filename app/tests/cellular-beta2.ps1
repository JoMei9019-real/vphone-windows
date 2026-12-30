# Headless tests using temporary phone folders. Never touch the user's device list.
$ErrorActionPreference = 'Stop'
$app = Split-Path $PSScriptRoot -Parent
$workRoot = Join-Path ([IO.Path]::GetTempPath()) ('vphone-check-' + [guid]::NewGuid().ToString('N'))
$previousLocal = $env:LOCALAPPDATA; $previousApp = $env:APPDATA; $previousTemp = $env:TEMP
function Check([bool]$Pass, $Label) { if (-not $Pass) { throw "Failed - $Label" }; "ok  $Label" }
try {
    [void][IO.Directory]::CreateDirectory($workRoot)
    $env:LOCALAPPDATA = $workRoot; $env:APPDATA = $workRoot; $env:TEMP = $workRoot
    . (Join-Path $app 'vphone-devices.ps1')
    foreach ($src in 'vphone.ps1','vphone-make.ps1','vphone-ctl.ps1') {
        $tokens = $null; $errors = $null
        $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $app $src), [ref]$tokens, [ref]$errors)
        if ($errors.Count) { throw $errors[0] }
        foreach ($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and
            $n.Name -in 'Get-NewPhoneFolder','Get-PhoneConfig','Invoke-VphoneGLESSetup','Receive-VphoneGLESFile'}, $true)) {
            . ([scriptblock]::Create($fn.Extent.Text))
        }
    }
    $legacy = $PhoneDevices[0]
    $light = $PhoneDevices | Where-Object { $_.Ios -eq '26.6.2' -and $_.Scale -eq 1 }
    $sharp = $PhoneDevices | Where-Object { $_.Ios -eq '26.6.2' -and $_.Scale -eq 2 }
    Check ($legacy.Ios -eq '27.0.1' -and $legacy.Id -eq 'iPhone17,3' -and $legacy.Scale -eq 2) 'Beta 1 default'
    $old = Get-NewPhoneFolder $legacy
    [void][IO.Directory]::CreateDirectory($old)
    [IO.File]::WriteAllText((Join-Path $old 'Disk.img'), 'existing phone')
    $new = Get-NewPhoneFolder $light
    Check ($new -ne $old -and $new -ne (Get-NewPhoneFolder $sharp)) 'Separate folders for 1x, 2x and iOS 27'
    $fw = 'iPhone17,3_26.6.2_23G90_Restore.ipsw'
    Check ($fw -like (Get-PhoneFirmwarePattern $light) -and $fw -like (Get-PhoneFirmwarePattern $sharp) -and $fw -notlike (Get-PhoneFirmwarePattern $legacy)) 'Firmware cache is version-specific'
    [void][IO.Directory]::CreateDirectory((Join-Path $new 'iPhone17,3_26.6.2_23G90_Restore'))
    [IO.File]::WriteAllText((Join-Path $new 'config.plist'), '<plist><dict><key>guestProductType</key><string>iPhone17,3</string></dict></plist>')
    [IO.File]::WriteAllText((Join-Path $new 'gfx-res'), '430x932')
    [IO.File]::WriteAllText((Join-Path $new 'ecid'), '0x1234')
    $detail = Get-PhoneInfo $new
    Check ($detail.Ios -eq '26.6.2' -and $detail.Id -eq 'iPhone17,3' -and $detail.Title -eq $light.Title -and (Get-PhoneConfig $new).Res -eq '430x932') '1x guest recognition and resolution'
    Check ((Get-NewPhoneFolder $light) -ne $new) 'No reuse of a populated folder'
    Set-PhonePerformance $old 6 6
    $v = Get-PhonePerformance $old; $other = Get-PhonePerformance $new
    Check ($v.Ram -eq 6 -and $v.Cpu -eq 6 -and $other.Ram -eq 8 -and $other.Cpu -eq 0) 'Preferences isolated per phone'
    Set-PhonePerformance $old 8 4
    Check ((Get-PhonePerformance $old).Cpu -eq 4) 'Replace previous preferences'
    $path = Get-PerformancePath $old
    [IO.File]::WriteAllText($path,'{"Ram":0,"Cpu":100}')
    Check ((Get-PhonePerformance $old).Cpu -eq 0 -and (Get-PhonePerformance $old).Ram -eq 8) 'Invalid data falls back to defaults'
    Set-PhonePerformance $old 8 0
    Check (-not (Test-Path -LiteralPath $path)) 'Reset to Beta 1 defaults'
    Check ([IO.File]::ReadAllText((Join-Path $old 'Disk.img')) -eq 'existing phone' -and @(Get-ChildItem -LiteralPath $old -Force).Count -eq 1) 'No files changed in Beta 1 phone'
    # Simulate the truncated read seen during first boot, then success.
    $script:count = 0
    function Invoke-VphonedHttp($method) {
        if ($method -ne 'GET') { throw 'Unexpected write' }
        $script:count++
        if ($script:count -lt 4) { throw 'incomplete HTTP body (7 of 12 bytes received)' }
    }
    function Enable-VphoneGLES {
        Receive-VphoneGLESFile '/test' 10 'test' 'Read test file'
        'Setup OK'
    }
    $pending = Join-Path $new '.opengles-pending'
    $log = Join-Path $new 'opengl-es.log'
    [IO.File]::WriteAllText($pending,'')
    $message = ''
    try { Invoke-VphoneGLESSetup $new } catch { $message = $_.Exception.Message }
    Check ($script:count -eq 2 -and $message -like '*attempt 2*' -and (Test-Path -LiteralPath $pending) -and [IO.File]::ReadAllText($log).Contains('7 of 12')) 'Two incomplete reads leave a useful log and pending marker'
    $result = Invoke-VphoneGLESSetup $new
    Check ($result -eq 'Setup OK' -and $script:count -eq 4 -and -not (Test-Path -LiteralPath $pending) -and [IO.File]::ReadAllText($log).Contains('Setup OK')) 'One successful retry clears the marker and updates the result'
} finally {
    $env:LOCALAPPDATA = $previousLocal; $env:APPDATA = $previousApp; $env:TEMP = $previousTemp
    if (Test-Path -LiteralPath $workRoot) { Remove-Item -LiteralPath $workRoot -Recurse -Force }
}
