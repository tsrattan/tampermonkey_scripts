# Lenel OnGuard 8.3 - first-session discovery script
# Run this inside the AVD session after logging into Lenel.
# This first version records window information and tests the supplied Alt+O, V shortcut.
# It deliberately does NOT toggle settings or move windows until the exact controls/titles
# have been confirmed during the first test.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms

if (-not ("LenelNative" -as [type])) {
    Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;

public class LenelNative {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder text, int count);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }
}
"@
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$logPath = Join-Path ([Environment]::GetFolderPath("Desktop")) "Lenel-window-discovery-$stamp.csv"

function Get-VisibleTopLevelWindows {
    $items = [System.Collections.Generic.List[object]]::new()

    $callback = [LenelNative+EnumWindowsProc]{
        param([IntPtr]$hWnd, [IntPtr]$lParam)

        if (-not [LenelNative]::IsWindowVisible($hWnd)) { return $true }

        $sb = [System.Text.StringBuilder]::new(512)
        [void][LenelNative]::GetWindowText($hWnd, $sb, $sb.Capacity)
        $title = $sb.ToString().Trim()
        if ([string]::IsNullOrWhiteSpace($title)) { return $true }

        [uint32]$processId = 0
        [void][LenelNative]::GetWindowThreadProcessId($hWnd, [ref]$processId)

        $processName = ""
        try {
            $processName = (Get-Process -Id $processId -ErrorAction Stop).ProcessName
        } catch {}

        $rect = New-Object LenelNative+RECT
        [void][LenelNative]::GetWindowRect($hWnd, [ref]$rect)

        $items.Add([pscustomobject]@{
            Handle = ('0x{0:X}' -f $hWnd.ToInt64())
            Title = $title
            Process = $processName
            PID = $processId
            Left = $rect.Left
            Top = $rect.Top
            Width = ($rect.Right - $rect.Left)
            Height = ($rect.Bottom - $rect.Top)
        }) | Out-Null

        return $true
    }

    [void][LenelNative]::EnumWindows($callback, [IntPtr]::Zero)
    return $items | Sort-Object Process, Title
}

function Save-WindowSnapshot {
    param([string]$Stage)

    $windows = @(Get-VisibleTopLevelWindows)
    $windows | Select-Object @{Name="Stage";Expression={$Stage}}, * |
        Export-Csv -Path $logPath -NoTypeInformation -Append

    Write-Host ""
    Write-Host "Visible windows - $Stage" -ForegroundColor Cyan
    $windows | Format-Table Process, PID, Title, Left, Top, Width, Height -AutoSize
    Write-Host "Snapshot appended to: $logPath" -ForegroundColor DarkGray
}

function Convert-Handle {
    param([string]$Value)
    $clean = $Value -replace '^0x', ''
    return [IntPtr]([Convert]::ToInt64($clean, 16))
}

Write-Host ""
Write-Host "Lenel OnGuard 8.3 - first-session discovery" -ForegroundColor Cyan
Write-Host "Log in to Lenel first. Keep the default Alarm Monitoring window open."
Write-Host "This script will not change filter checkboxes or persistent Lenel options."
Write-Host ""

Save-WindowSnapshot -Stage "Before-shortcut"

$lenelWindows = @(Get-VisibleTopLevelWindows | Where-Object {
    $_.Title -match "Alarm|Lenel|OnGuard|System Status|Cardholder|Map"
})

if ($lenelWindows.Count -gt 0) {
    Write-Host "Possible Lenel windows:" -ForegroundColor Cyan
    for ($i = 0; $i -lt $lenelWindows.Count; $i++) {
        Write-Host ("[{0}] {1}  ({2}, PID {3})" -f $i, $lenelWindows[$i].Title, $lenelWindows[$i].Process, $lenelWindows[$i].PID)
    }
} else {
    Write-Warning "No obvious Lenel window title was detected. The full window list is in the CSV log."
}

Write-Host ""
Write-Host "Click the DEFAULT ALARM MONITOR window so it is active."
[void](Read-Host "When the default Alarm Monitor is active, press Enter")

Write-Host "Sending Alt+O, then V (the shortcut you reported)..." -ForegroundColor Yellow
[System.Windows.Forms.SendKeys]::SendWait("%o")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("v")
Start-Sleep -Milliseconds 800

Save-WindowSnapshot -Stage "After-AltO-V"

Write-Host ""
Write-Host "Please inspect what opened in Lenel."
Write-Host "Do not change any checkboxes yet. We first need to confirm the exact dialog/menu."
[void](Read-Host "After you have inspected it, press Enter to take another snapshot")

Save-WindowSnapshot -Stage "After-inspection"

Write-Host ""
Write-Host "Discovery test complete." -ForegroundColor Green
Write-Host "Please keep this CSV log. It records visible window titles and positions."
Write-Host "CSV: $logPath"
Write-Host ""
Write-Host "Next step: use the log and your notes/screenshots to add the exact filter, tree,"
Write-Host "and window-layout actions. This version intentionally avoids guessing menu items."
