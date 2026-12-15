#requires -version 5.1
<#
Lenel OnGuard 8.3 - interactive UI Automation starter
Run AFTER signing in and when the default Alarm Monitoring window is open.

What it attempts:
  1. Find the active/visible Lenel Alarm Monitoring window.
  2. Open Configure > Alarm Filter and set Access Granted OFF.
  3. Open the System Status window (you choose its menu command when prompted).
  4. Open Configure > System Status Options and set Offline + Masked ON,
     and other named status checkboxes OFF where they are exposed as checkboxes.
  5. Save a window inventory to the Desktop for the next layout step.

Important:
  - UI Automation depends on controls being exposed by this Lenel build.
  - The script stops rather than guessing if a menu/control is missing or ambiguous.
  - It does not change the automatic Maps/Cardholder/Video startup preferences,
    because the exact option names and current checkbox states must be confirmed.
  - It does not create a second Alarm Monitor yet; the exact 8.3 command is unverified.
#>

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms

$desktop = [Environment]::GetFolderPath('Desktop')
$log = Join-Path $desktop ("Lenel-Automation-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")
Start-Transcript -Path $log -Force | Out-Null

function Write-Step($s) { Write-Host "`n=== $s ===" -ForegroundColor Cyan }

function Get-TopWindows {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $cond = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
        [System.Windows.Automation.ControlType]::Window
    )
    $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
}

function Get-ElementText($el) {
    try { return [string]$el.Current.Name } catch { return '' }
}

function Show-WindowInventory {
    Write-Step 'Visible top-level windows'
    $wins = Get-TopWindows
    $rows = for ($i=0; $i -lt $wins.Count; $i++) {
        [pscustomobject]@{ Index=$i; Title=(Get-ElementText $wins[$i]); Class=$wins[$i].Current.ClassName; ProcessId=$wins[$i].Current.ProcessId }
    }
    $rows | Format-Table -AutoSize
    $rows | Out-String | Add-Content -Path $log
}

function Find-WindowByTitle {
    param([string]$Pattern)
    $wins = Get-TopWindows
    $matches = @()
    for ($i=0; $i -lt $wins.Count; $i++) {
        $t = Get-ElementText $wins[$i]
        if ($t -match $Pattern) { $matches += ,$wins[$i] }
    }
    if ($matches.Count -eq 0) { throw "No top-level window title matched '$Pattern'. See inventory in $log" }
    if ($matches.Count -eq 1) { return $matches[0] }
    Write-Host "More than one window matched '$Pattern':" -ForegroundColor Yellow
    for ($i=0; $i -lt $matches.Count; $i++) { Write-Host "[$i] $(Get-ElementText $matches[$i])" }
    $n = [int](Read-Host 'Enter the index to use')
    if ($n -lt 0 -or $n -ge $matches.Count) { throw 'Invalid window selection.' }
    return $matches[$n]
}

function Find-DescendantsByName {
    param($Root, [string]$Name)
    $condition = New-Object System.Windows.Automation.PropertyCondition(
        [System.Windows.Automation.AutomationElement]::NameProperty, $Name
    )
    return $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)
}

function Invoke-NamedControl {
    param($Root, [string]$Name, [switch]$Optional)
    $found = Find-DescendantsByName -Root $Root -Name $Name
    if ($found.Count -eq 0) {
        if ($Optional) { Write-Warning "Control '$Name' not found."; return $false }
        throw "Control '$Name' not found in '$(Get-ElementText $Root)'."
    }
    if ($found.Count -gt 1) {
        throw "Found $($found.Count) controls named '$Name' in '$(Get-ElementText $Root)'; refusing to guess."
    }
    $el = $found[0]
    try {
        $p = $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
        $p.Invoke()
        return $true
    } catch {
        try {
            $p = $el.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
            $p.Select()
            return $true
        } catch {
            throw "Control '$Name' exists but has no supported Invoke/SelectionItem pattern."
        }
    }
}

function Set-CheckboxByName {
    param($Root, [string]$Name, [bool]$Desired, [switch]$Optional)
    $found = Find-DescendantsByName -Root $Root -Name $Name
    if ($found.Count -eq 0) {
        if ($Optional) { Write-Warning "Checkbox '$Name' not found; skipped."; return $false }
        throw "Checkbox '$Name' not found in '$(Get-ElementText $Root)'."
    }
    if ($found.Count -gt 1) { throw "Multiple controls named '$Name'; refusing to guess." }
    $el = $found[0]
    try { $p = $el.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern) }
    catch { throw "'$Name' is not exposed as a toggle/checkbox control." }
    $state = $p.Current.ToggleState
    $want = if ($Desired) { [System.Windows.Automation.ToggleState]::On } else { [System.Windows.Automation.ToggleState]::Off }
    if ($state -ne $want) { $p.Toggle() }
    $after = $p.Current.ToggleState
    if ($after -ne $want) { throw "Could not set '$Name' to $Desired." }
    Write-Host ("Set '{0}' = {1}" -f $Name, $Desired) -ForegroundColor Green
    return $true
}

function Open-MenuPath {
    param($Root, [string[]]$Path)
    foreach ($name in $Path) {
        Write-Host "Opening menu item: $name"
        [void](Invoke-NamedControl -Root $Root -Name $name)
        Start-Sleep -Milliseconds 350
    }
}

try {
    Write-Host 'Lenel OnGuard 8.3 interactive automation' -ForegroundColor Green
    Write-Host 'Ensure you are signed in and the default Alarm Monitoring panel is open.'
    [void](Read-Host 'Press Enter to begin')

    Show-WindowInventory
    $alarm = Find-WindowByTitle -Pattern 'Alarm'
    try { $alarm.SetFocus() } catch {}
    Start-Sleep -Milliseconds 300

    Write-Step 'Open Configure > Alarm Filter'
    Open-MenuPath -Root $alarm -Path @('Configure','Alarm Filter')
    Start-Sleep -Milliseconds 500

    # Find the filter dialog among top-level windows; title can vary by OnGuard language/build.
    Show-WindowInventory
    $filter = Find-WindowByTitle -Pattern 'Alarm Filter|Filter'
    Set-CheckboxByName -Root $filter -Name 'Access Granted' -Desired $false
    [void](Read-Host 'Review the Alarm Filter dialog. Press Enter to click OK')
    [void](Invoke-NamedControl -Root $filter -Name 'OK')
    Start-Sleep -Milliseconds 500

    Write-Step 'System Status window'
    Write-Host 'The exact menu command to open System Status / a second tree has not been verified.'
    Write-Host 'Open the System Status window manually now. Keep the default Alarm Monitor open.'
    [void](Read-Host 'When the System Status window is open, press Enter')
    Show-WindowInventory
    $status = Find-WindowByTitle -Pattern 'System Status'

    Write-Step 'Open Configure > System Status Options'
    Open-MenuPath -Root $status -Path @('Configure','System Status Options')
    Start-Sleep -Milliseconds 500
    Show-WindowInventory
    $opts = Find-WindowByTitle -Pattern 'System Status Options|Status Options'

    # Exact labels can differ by installation. Required targets are strict; other known
    # status labels are optional and are only changed if exposed as uniquely named checkboxes.
    $knownOff = @('Active Devices','Normal Devices','In Alarm Devices','In Trouble Devices',
                  'Acknowledged Devices','Shunted Devices','Disabled Devices')
    foreach ($name in $knownOff) {
        [void](Set-CheckboxByName -Root $opts -Name $name -Desired $false -Optional)
    }
    [void](Set-CheckboxByName -Root $opts -Name 'Offline Devices' -Desired $true)
    [void](Set-CheckboxByName -Root $opts -Name 'Masked Devices' -Desired $true)

    [void](Read-Host 'Review System Status Options carefully. Press Enter to click OK')
    [void](Invoke-NamedControl -Root $opts -Name 'OK')
    Write-Step 'Completed supported settings'
    Write-Host 'Alarm Filter: Access Granted OFF.'
    Write-Host 'System Status Options: Offline + Masked ON; optional named statuses cleared where found.'
    Write-Host 'A second Alarm Monitor, automatic-launch preferences, and window positioning are not automated yet.'
    Write-Host "Log saved to: $log"
}
catch {
    Write-Host "`nStopped safely: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Diagnostic log: $log" -ForegroundColor Yellow
}
finally {
    try { Stop-Transcript | Out-Null } catch {}
    [void](Read-Host 'Press Enter to close')
}
