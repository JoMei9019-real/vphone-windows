# Cellular simulation for the native Windows phone maker. Only the existing local
# vphoned connection is used. Network routing and real subscriptions stay as-is.
function Get-VPhoneCellular {
    try { $s = Invoke-Vphoned 'cellular.get' @{} 12000 }
    catch {
        if ("$_" -match 'unknown|unsupported|not.found|no.such|not.implemented|method_not|32601') {
            throw 'This phone predates Cellular. Make a new iPhone with the Cellular installer. Keep the old folder.'
        }
        throw
    }
    if ($s.provider_running -ne $true) {
        throw 'The simulated SIM provider is unavailable. Use a new iPhone made with the native Cellular maker.'
    }
    if ($null -eq $s.state -or $null -eq $s.carrier1 -or $null -eq $s.carrier2) {
        throw 'This phone returned an incomplete SIM profile. No changes were made.'
    }
    return $s
}

function Set-VPhoneCellular($Previous, [hashtable]$Profile) {
    # The guest replaces the whole configuration. The state token does not
    # cover either carrier label, so compare those separately before writing.
    foreach ($n in 1,2) {
        $carrier = ([string]$Profile["carrier$n"]).Trim()
        if (-not $carrier -or $carrier.Length -gt 32 -or $carrier -match '[\p{Cc}\p{Zl}\p{Zp}]') {
            throw "SIM $n needs a carrier name of 1 to 32 characters."
        }
        $Profile["carrier$n"] = $carrier
        $radio = $Profile["line$n"]
        if ($radio -cnotin 'off','wcdma','lte','nrnsa','nr') { throw "Invalid SIM $n network." }
        if ($radio -eq 'off' -and $Profile["line$($n)_enabled"]) { throw "SIM $n is absent." }
    }
    $active = @(1,2 | Where-Object { $Profile["line$($_)_enabled"] })
    if ($Profile.data_line -ne 0 -and $Profile.data_line -notin $active) { throw 'Select an active SIM for data.' }
    if (($active.Count -and $Profile.voice_line -notin $active) -or
        (-not $active.Count -and $Profile.voice_line -ne 0)) { throw 'Select an active default line.' }
    $now = Get-VPhoneCellular
    if ($Previous.state -ne $now.state -or $Previous.carrier1 -cne $now.carrier1 -or $Previous.carrier2 -cne $now.carrier2) {
        throw 'The phone changed. Click Reload and review its current SIMs.'
    }
    $Profile.expected_state = [int]$Previous.state
    $null = Invoke-Vphoned 'cellular.set' $Profile 20000
    $after = Get-VPhoneCellular
    foreach ($key in $Profile.Keys) {
        if ($key -ne 'expected_state' -and $after.$key -cne $Profile[$key]) {
            throw 'The phone reports a different SIM profile. Click Reload to check.'
        }
    }
    return $after
}

function Show-VPhoneCellular($Owner, $Later) {
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Cellular  |  vphone'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.StartPosition = 'CenterParent'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.ShowInTaskbar = $false
    $dialog.AutoScaleDimensions = [Drawing.SizeF]::new(96,96)
    $dialog.AutoScaleMode = 'Dpi'
    $dialog.ClientSize = [Drawing.Size]::new(564,424)
    $font = [Drawing.Font]::new('Segoe UI',10)
    $dialog.Font = $font
    $dialog.SuspendLayout()
    $add = {
        param($kind,$title,$x,$y,$w,$h)
        $ctl = New-Object "System.Windows.Forms.$kind"
        $ctl.Text = $title
        $ctl.SetBounds($x,$y,$w,$h)
        $dialog.Controls.Add($ctl)
        return $ctl
    }
    $combo = {
        param($title,$x,$y,$w,$items)
        $c = & $add 'ComboBox' '' $x $y $w 30
        $c.AccessibleName = $title
        $c.DropDownStyle = 'DropDownList'
        $c.Items.AddRange([object[]]$items)
        return $c
    }
    $master = & $add 'CheckBox' 'Simulate cellular service' 22 17 264 31
    $preset = & $add 'Button' 'Vodafone.de  /  5G SA' 333 15 209 34
    $null = & $add 'Label' 'Display only. Calls and internet routing stay unchanged.' 23 55 520 26
    $null = & $add 'Label' 'Carrier name' 23 97 202 24
    $null = & $add 'Label' 'Network' 249 97 165 24
    $radios = @('off','wcdma','lte','nrnsa','nr')
    $names = @('No SIM','3G (WCDMA)','4G (LTE)','5G (NSA)','5G (SA)')
    $rows = foreach ($n in 1,2) {
        $y = 120 + 46 * ($n - 1)
        $carrier = & $combo "SIM $n carrier" 23 $y 211 @('Vodafone.de','Telekom.de','o2-de','1&1','BICS')
        $carrier.DropDownStyle = 'DropDown'
        $carrier.MaxLength = 32
        $radio = & $combo "SIM $n network" 249 $y 163 $names
        $power = & $add 'CheckBox' "SIM $n on" 430 $y 115 26
        [pscustomobject]@{ carrier = $carrier; radio = $radio; power = $power }
    }
    $null = & $add 'Label' 'Mobile data' 23 215 210 23
    $null = & $add 'Label' 'Default line' 249 215 200 23
    $data = & $combo 'Mobile data' 23 238 211 @('Off','SIM 1','SIM 2')
    $voice = & $combo 'Default line' 249 238 163 @('None','SIM 1','SIM 2')
    $message = & $add 'Label' '' 23 284 518 76
    $reload = & $add 'Button' 'Reload' 22 368 110 35
    $apply = & $add 'Button' 'Apply' 310 368 110 35
    $close = & $add 'Button' 'Close' 432 368 110 35
    $close.DialogResult = 'Cancel'
    $dialog.CancelButton = $close
    $dialog.AcceptButton = $apply
    $ui = @{ busy=$false; previous=$null; filling=$false }
    $sync = {
        $ready = -not $ui.busy -and $null -ne $ui.previous
        $master.Enabled = $ready
        $preset.Enabled = $ready
        $reload.Enabled = -not $ui.busy
        $apply.Enabled = $ready
        $active = @()
        foreach ($idx in 0,1) {
            $r = $rows[$idx]
            $installed = $r.radio.SelectedIndex -gt 0
            $r.radio.Enabled = $ready -and $master.Checked
            $r.carrier.Enabled = $r.radio.Enabled -and $installed
            $r.power.Enabled = $r.carrier.Enabled
            if ($installed -and $r.power.Checked) { $active += ($idx + 1) }
        }
        $data.Enabled = $voice.Enabled = $ready -and $master.Checked -and $active.Count -gt 0
        if ($voice.SelectedIndex -notin $active) {
            $voice.SelectedIndex = if ($active.Count) { $active[0] } else { 0 }
        }
        if ($data.SelectedIndex -notin $active) { $data.SelectedIndex = 0 }
    }.GetNewClosure()
    foreach ($r in $rows) {
        $row = $r
        $row.radio.Add_SelectedIndexChanged({
            if ($ui.filling) { return }
            $row.power.Checked = $row.radio.SelectedIndex -gt 0
            & $sync
        }.GetNewClosure())
        $row.power.Add_CheckedChanged({ if (-not $ui.filling) { & $sync } }.GetNewClosure())
    }
    $master.Add_CheckedChanged({ if (-not $ui.filling) { & $sync } }.GetNewClosure())
    $preset.Add_Click({
        $master.Checked = $true
        $rows[0].carrier.Text = 'Vodafone.de'
        $rows[0].radio.SelectedIndex = 4
        $rows[0].power.Checked = $true
        $data.SelectedIndex = 1
        $voice.SelectedIndex = 1
        & $sync
        $message.Text = 'Vodafone.de on SIM 1. Click Apply to send this profile to iOS.'
    }.GetNewClosure())
    # Capture the dialog's controls here. A closure inside the worker request
    # would capture only the request's local variables, losing the form.
    $finished = {
        param($s,$failure)
        if ($dialog.IsDisposed) { return }
        $ui.busy = $false
        if ($failure) {
            $message.ForeColor = [Drawing.Color]::Firebrick
            $message.Text = $failure
            if (-not $ui.saving) { $ui.previous = $null }
        } else {
            $ui.filling = $true
            $ui.previous = $s
            $master.Checked = $s.enabled
            foreach ($n in 1,2) {
                $r = $rows[$n-1]
                $r.radio.SelectedIndex = [array]::IndexOf($radios, $s."line$n")
                $r.carrier.Text = $s."carrier$n"
                $r.power.Checked = $s."line$($n)_enabled"
            }
            $voice.SelectedIndex = $s.voice_line
            $data.SelectedIndex = $s.data_line
            $ui.filling = $false
            $message.Text = if ($ui.saving) { 'Verified on the phone. Reopen iOS Settings if the Cellular entry has not refreshed.' }
                            else { 'Choose a carrier or type your own. iOS uses the same 5G symbol for both 5G modes in this simulation.' }
        }
        & $sync
    }.GetNewClosure()
    $load = {
        param([bool]$saving)
        if ($ui.busy) { return }
        $ui.busy = $true
        $message.ForeColor = [Drawing.SystemColors]::ControlText
        $message.Text = if ($saving) { 'Applying SIMs and checking the result...' } else { 'Reading SIMs from iOS...' }
        $operation = 'Get-VPhoneCellular'
        $values = $null
        if ($saving) {
            $profile = @{enabled=$master.Checked; data_line=$data.SelectedIndex; voice_line=$voice.SelectedIndex}
            foreach ($n in 1,2) {
                $r = $rows[$n-1]
                $profile["line$n"] = $radios[$r.radio.SelectedIndex]
                $profile["line$($n)_enabled"] = $r.power.Checked
                $profile["carrier$n"] = $r.carrier.Text
            }
            $operation = 'Set-VPhoneCellular'
            $values = @($ui.previous, $profile)
        }
        & $sync
        $ui.saving = $saving
        & $Later $operation $values $finished
    }.GetNewClosure()
    $reload.Add_Click({ & $load $false }.GetNewClosure())
    $apply.Add_Click({ & $load $true }.GetNewClosure())
    $dialog.Add_Shown({ & $load $false }.GetNewClosure())
    $dialog.ResumeLayout()
    try { [void]$dialog.ShowDialog($Owner) }
    finally { $dialog.Dispose(); $font.Dispose() }
}
