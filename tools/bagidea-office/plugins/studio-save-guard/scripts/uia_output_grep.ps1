# 💾 Studio Save Guard — อ่านข้อความใน UI ของ Studio (ใช้ยืนยัน Output pane ด้วยตา)
#
# ใช้ตอนอยากรู้ว่า Studio "แสดง" อะไรอยู่จริง เช่นบรรทัด Saved new changes ใน Output pane
# อ่านอย่างเดียว ไม่กดอะไรทั้งนั้น
#
# พอร์ตจากรุ่น 2026-09-21 20:28 พร้อม trap ที่แก้แล้ว: ไม่ใช้ $proc.MainWindowHandle
# (ถ้าเมนูเปิดค้าง handle นั้นจะชี้ไป popup แล้ว descendants จะเหลือไม่กี่ตัว) —
# เดิน UIA RootElement หา ClassName = RBX::Studio::MainWindow แทน และหาโปรเซสตามชื่อ
param(
  [string]$Match = "Saved new changes",
  [string]$ProcessName = "RobloxStudioBeta",
  [int]$Max = 40
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$TRUE_COND = [System.Windows.Automation.Condition]::TrueCondition

$pids = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
if ($pids.Count -eq 0) { throw "ไม่พบโปรเซส $ProcessName — Studio ไม่ได้เปิดอยู่" }

$root = $null
foreach ($w in $AE::RootElement.FindAll($TS::Children, $TRUE_COND)) {
  try {
    if ($w.Current.ClassName -eq 'RBX::Studio::MainWindow' -and $pids -contains $w.Current.ProcessId) { $root = $w; break }
  } catch { }
}
if ($null -eq $root) { throw "ไม่พบหน้าต่าง RBX::Studio::MainWindow" }
Write-Output ("STUDIO_PID " + $root.Current.ProcessId + " [" + $root.Current.Name + "]")

$all = $root.FindAll($TS::Descendants, $TRUE_COND)
Write-Output ("descendants=" + $all.Count)
$hits = 0
foreach ($e in $all) {
  if ($hits -ge $Max) { break }
  try { $n = $e.Current.Name } catch { continue }
  if ($n -and $n -like ("*" + $Match + "*")) {
    Write-Output ("HIT [" + $e.Current.ControlType.ProgrammaticName + "] " + $n)
    $hits++
  }
}
Write-Output ("hits=" + $hits)
