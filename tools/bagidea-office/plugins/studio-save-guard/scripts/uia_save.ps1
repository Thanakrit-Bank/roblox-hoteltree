# 💾 Studio Save Guard — กดเมนู File ▸ "Save to Roblox" ด้วย UI Automation
#
# ห้ามใช้ SendKeys: ที่เครื่องนี้ SendKeys "^s" ทำให้เพลสถูกปิด (บันทึกไว้ 2026-09-21)
# และสคริปต์นี้แตะ MenuItem ชื่อ "Save to Roblox" ชื่อเดียวเท่านั้น — ไม่มีทางไปโดน
# "Publish to Roblox" หรือปุ่ม Play เพราะไม่เคยค้นหามันเลย
#
# trap ที่แก้แล้วเมื่อ 2026-09-21 20:29 และพอร์ตมาไว้ที่นี่ครบ:
#   1) $proc.MainWindowHandle ชี้ไป popup ของเมนูได้ถ้าเมนูเปิดค้าง → เดิน UIA RootElement
#      หาหน้าต่างที่ ClassName = RBX::Studio::MainWindow แทน
#   2) เมนู File ไม่หุบเองหลัง Invoke → สั่ง Collapse เสมอ (ทั้งตอนสำเร็จและตอน throw)
#   3) PID เปลี่ยนทุกครั้งที่เปิด Studio ใหม่ → หาโปรเซสจาก "ชื่อ" ไม่ฮาร์ดโค้ด pid
#
# -DryRun ทำทุกอย่าง (หาหน้าต่าง กางเมนู เจอรายการ ตรวจชื่อ) ยกเว้น Invoke
param(
  [switch]$DryRun,
  [string]$ProcessName = "RobloxStudioBeta",
  [int]$MenuWaitMs = 600,
  [int]$CollapseAfterSec = 3
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$AE = [System.Windows.Automation.AutomationElement]
$CT = [System.Windows.Automation.ControlType]
$TS = [System.Windows.Automation.TreeScope]
$TRUE_COND = [System.Windows.Automation.Condition]::TrueCondition

# ชื่อที่สคริปต์นี้ยอมกด — ชื่อเดียว ตรงตัวพิมพ์
$MENU_ITEM = "Save to Roblox"

# --- 1) หาหน้าต่างหลักของ Studio จาก UIA RootElement (ไม่ใช่ MainWindowHandle) ---
$pids = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
if ($pids.Count -eq 0) { throw "ไม่พบโปรเซส $ProcessName — Studio ไม่ได้เปิดอยู่" }

$windows = @()
foreach ($w in $AE::RootElement.FindAll($TS::Children, $TRUE_COND)) {
  try {
    if ($w.Current.ClassName -eq 'RBX::Studio::MainWindow' -and $pids -contains $w.Current.ProcessId) { $windows += $w }
  } catch { }   # หน้าต่างปิดไประหว่างเดิน tree — ข้ามไป
}
if ($windows.Count -eq 0) { throw "ไม่พบหน้าต่าง RBX::Studio::MainWindow (เจอโปรเซส $($pids -join ',') แต่ไม่มีหน้าต่างหลัก)" }
if ($windows.Count -gt 1) { throw "เจอหน้าต่าง RBX::Studio::MainWindow $($windows.Count) บาน — กำกวมเกินกว่าจะเซฟ ปิดให้เหลือบานเดียวก่อน" }
$root = $windows[0]
Write-Output ("STUDIO_PID " + $root.Current.ProcessId + " [" + $root.Current.Name + "]")
Write-Output ("WINDOW class=[" + $root.Current.ClassName + "] handle=" + $root.Current.NativeWindowHandle)

# --- 2) กางเมนู File ---
$bar = $root.FindFirst($TS::Descendants,
  (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::MenuBar)))
if ($null -eq $bar) { throw "ไม่พบ MenuBar ในหน้าต่าง Studio" }
$file = $bar.FindFirst($TS::Children,
  (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, "File")))
if ($null -eq $file) { throw "ไม่พบเมนู File" }

$exp = $file.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
$exp.Expand()
Start-Sleep -Milliseconds $MenuWaitMs

# หุบเมนูให้ได้เสมอไม่ว่าจะจบทางไหน — เมนูที่ค้างเปิดคือ trap ข้อ 1 ที่ทำให้รอบถัดไปพัง
function Close-FileMenu($exp) {
  try { $exp.Collapse(); Write-Output ("COLLAPSED_AT " + (Get-Date -Format "HH:mm:ss.fff")) }
  catch { Write-Output ("COLLAPSE_FAILED " + $_.Exception.Message) }
}

try {
  # --- 3) หา MenuItem ชื่อ "Save to Roblox" เป๊ะๆ ---
  $cond = New-Object System.Windows.Automation.AndCondition(
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::MenuItem)),
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $MENU_ITEM))
  )
  $item = $root.FindFirst($TS::Descendants, $cond)
  if ($null -eq $item) { throw "ไม่พบ MenuItem ชื่อ `"$MENU_ITEM`"" }
  if ($item.Current.Name -ne $MENU_ITEM) { throw ("ชื่อไม่ตรง: [" + $item.Current.Name + "]") }   # กันพลาดชั้นสุดท้าย
  Write-Output ("TARGET name=[" + $item.Current.Name + "] class=[" + $item.Current.ClassName + "] enabled=" + $item.Current.IsEnabled)
  if (-not $item.Current.IsEnabled) { throw "MenuItem `"$MENU_ITEM`" ถูก disable อยู่ (เพลสยังไม่ผูกกับ Roblox?)" }

  if ($DryRun) {
    Write-Output "DRYRUN_OK ไม่ได้กด"
    Close-FileMenu $exp
    exit 0
  }

  # --- 4) กด ---
  $inv = $item.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
  Write-Output ("INVOKE_AT " + (Get-Date -Format "HH:mm:ss.fff"))
  $inv.Invoke()
  Write-Output "INVOKED"

  # รอให้ save-to-cloud เริ่มก่อนแล้วค่อยหุบเมนู (trap ข้อ 2)
  Start-Sleep -Seconds $CollapseAfterSec
  Close-FileMenu $exp
  exit 0
}
catch {
  Close-FileMenu $exp
  throw
}
