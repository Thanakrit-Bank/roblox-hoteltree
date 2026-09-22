# 💾 Studio Save Guard — ถ่ายภาพหน้าต่าง Studio ไว้เป็นหลักฐาน (เช่น Output pane หลังเซฟ)
#
# พอร์ตจากรุ่น 2026-09-21 20:30: หา MainWindow จาก UIA RootElement ด้วย ClassName
# เพราะ $proc.MainWindowHandle ชี้ไป popup ของเมนูได้ถ้าเมนูเปิดค้าง — ภาพที่ได้จะกลาย
# เป็นกล่องเมนูเล็กๆ แทนหน้าต่างทั้งบาน
param(
  [string]$Out = "",
  [string]$ProcessName = "RobloxStudioBeta"
)
$ErrorActionPreference = 'Stop'
if (-not $Out) { $Out = Join-Path $env:TEMP ("studio_capture_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".png") }
$dir = Split-Path -Parent $Out
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public struct RECT { public int Left, Top, Right, Bottom; }
public class SsgWin {
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int n);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
}
"@
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$TRUE_COND = [System.Windows.Automation.Condition]::TrueCondition

$pids = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
if ($pids.Count -eq 0) { throw "ไม่พบโปรเซส $ProcessName — Studio ไม่ได้เปิดอยู่" }

$h = [IntPtr]::Zero
foreach ($w in $AE::RootElement.FindAll($TS::Children, $TRUE_COND)) {
  try {
    if ($w.Current.ClassName -eq 'RBX::Studio::MainWindow' -and $pids -contains $w.Current.ProcessId) {
      $h = [IntPtr]$w.Current.NativeWindowHandle
      break
    }
  } catch { }
}
if ($h -eq [IntPtr]::Zero) { throw "ไม่พบหน้าต่าง RBX::Studio::MainWindow" }

if ([SsgWin]::IsIconic($h)) { [void][SsgWin]::ShowWindow($h, 9) }   # 9 = SW_RESTORE
[void][SsgWin]::SetForegroundWindow($h)
Start-Sleep -Milliseconds 500

$r = New-Object RECT
[void][SsgWin]::GetWindowRect($h, [ref]$r)
$w = $r.Right - $r.Left
$ht = $r.Bottom - $r.Top
if ($w -le 0 -or $ht -le 0) { throw "ขนาดหน้าต่างผิดปกติ ($w x $ht)" }

$bmp = New-Object System.Drawing.Bitmap($w, $ht)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
$g.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output ("SAVED " + $Out + " " + $w + "x" + $ht + " rect=" + $r.Left + "," + $r.Top)
