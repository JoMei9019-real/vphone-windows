# Exercise the real form's event handlers on hosts without WinForms.
# The stand-ins store control values and dispatch events. No screen is drawn.
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
namespace Sim {
public class Control : IDisposable {
 public object Text, FormBorderStyle, StartPosition, MaximizeBox, MinimizeBox, ShowInTaskbar, AutoScaleDimensions, AutoScaleMode, ClientSize,Font, AccessibleName, DropDownStyle,MaxLength,CancelButton,AcceptButton,DialogResult,ForeColor,IsDisposed=false;
 public bool Enabled=true;
 public List<object> Controls = new List<object>(), Items=new List<object>();
 public int SelectedIndex {get{return idx;} set{bool diff=idx!=value;idx=value;if (diff && Changed!=null)Changed();}}
 public bool Checked {get{return chk;} set{bool diff=chk!=value;chk=value;if (diff && Changed!=null)Changed();}}
 int idx = -1;bool chk;
 public Action Changed, Click, Shown;
 public void Add_Shown(Action a){Shown=a;}
 public void Add_Click(Action a){Click=a;}
 public void Add_SelectedIndexChanged(Action a){Changed=a;}
 public void Add_CheckedChanged(Action a){Changed=a;}
 public void SetBounds(int x,int y,int w,int h){}
 public void SuspendLayout(){}
 public void ResumeLayout(){}
 public void ShowDialog(object owner) {
    Shown();
    if(Controls.Count!=19)throw new Exception("Found "+Controls.Count+" controls");
    ((Control)Controls[1]).Click();
    ((Control)AcceptButton).Click();
    if(!((Control)Controls[15]).Text.ToString().StartsWith("Verified"))throw new Exception("Apply did not confirm the response");
    ((Control)Controls[9]).SelectedIndex=2;
    ((Control)Controls[8]).Text="Telekom.de";
    ((Control)Controls[13]).SelectedIndex=2;
    ((Control)AcceptButton).Click();
    ((Control)Controls[6]).SelectedIndex=0;
    ((Control)AcceptButton).Click();
    ((Control)Controls[9]).SelectedIndex=0;
    ((Control)AcceptButton).Click();
    ((Control)Controls[16]).Click();
 }
 public void Dispose(){}
}
public class Font : IDisposable {public Font(string s,int n){} public void Dispose(){}}
}
'@
$src = (Get-Content -Raw (Join-Path $PSScriptRoot '../vphone-cellular.ps1')).Replace('New-Object Windows.Forms.Form','[Sim.Control]::new()').Replace('New-Object "System.Windows.Forms.$kind"','[Sim.Control]::new()').Replace('[Drawing.Font]','[Sim.Font]')
. ([scriptblock]::Create($src))
$state = @{enabled=$true; line1="nr"; line2="off";line1_enabled=$true;line2_enabled=$false;carrier1="Carrier";carrier2="Carrier 2";data_line=1;voice_line=1;provider_running=$true;state=10}
$writes = New-Object Collections.ArrayList
function Invoke-Vphoned($method,$value,$timeout) {
 if ($method -eq 'cellular.set') {
    [void]$writes.Add($value.Clone())
    foreach($key in $value.Keys) {$script:state[$key]=$value[$key]}
    $script:state.state++
 }
 [pscustomobject]$script:state.Clone()
}
$bg = {
 param($command,$vals,$callback)
 if ($command -eq 'Get-VPhoneCellular') {$r = Get-VPhoneCellular} else {$r = Set-VPhoneCellular $vals[0] $vals[1]}
 & $callback $r $null
}
Show-VPhoneCellular $null $bg
$actual = @($writes | ForEach-Object { "{0} {1} {2} {3} {4}" -f $_.carrier1,$_.line1,$_.line2,$_.data_line,$_.voice_line })
$expected = @('Vodafone.de nr off 1 1','Vodafone.de nr lte 2 1','Vodafone.de off lte 2 2','Vodafone.de off off 0 0')
if (($actual -join '|') -ne ($expected -join '|')) { throw "Unexpected SIM sequence: $actual" }
'OK: preset, dual SIM, switch to line 2 and remove both SIMs through the dialog callbacks'
