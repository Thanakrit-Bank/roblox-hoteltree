# StudioShot: save the PNG Studio wrote for one screen_capture (docs/tech-spike.md, step 2).
#
# screen_capture returns the image inline only, but Studio also writes the same image as one
# PNG per capture to %LOCALAPPDATA%\Roblox\tmp-capture-storage\wob-<n>. So:
#   -Mark                          -> MARK <ticks of the newest file in the cache>  (before capturing)
#   -Since <mark> -Job <id> -I <i> -> copy the one new capture over outputs[i] of the job in /state
#   -Since <mark> -Out <png>       -> same, to an explicit path
# It copies only when exactly ONE file is newer than the mark and it starts with the PNG
# signature; 0 or more than 1 is an error (never guess). On success it prints SAVED <path>
# and the MARK to use for the next frame. The cache is only read: nothing is moved or deleted.
# Keep this file ASCII: Windows PowerShell 5.1 reads BOM-less scripts in the ANSI codepage.
[CmdletBinding(DefaultParameterSetName = 'Mark')]
param(
  [Parameter(ParameterSetName = 'Mark', Mandatory = $true)] [switch] $Mark,
  [Parameter(ParameterSetName = 'Job', Mandatory = $true)]
  [Parameter(ParameterSetName = 'Out', Mandatory = $true)] [long] $Since,
  [Parameter(ParameterSetName = 'Job', Mandatory = $true)] [string] $Job,
  [Parameter(ParameterSetName = 'Job', Mandatory = $true)] [int] $I,
  [Parameter(ParameterSetName = 'Out', Mandatory = $true)] [string] $Out,
  [string] $Cache = (Join-Path $env:LOCALAPPDATA 'Roblox\tmp-capture-storage'),
  [string] $State = 'http://127.0.0.1:8787/plugin/studioshot/state',
  [int] $WaitMs = 5000
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false # Thai paths in SAVED

function Say([string] $line) { [Console]::Out.WriteLine($line) }
function Fail([string] $msg) { [Console]::Error.WriteLine("ERROR $msg"); exit 1 }

function Get-Captures {
  if (-not (Test-Path -LiteralPath $Cache -PathType Container)) { return @() }
  return @(Get-ChildItem -LiteralPath $Cache -File -Force)
}

function Test-Png([string] $file) {
  $sig = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
  $buf = New-Object byte[] 8
  $fs = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
  try { $n = $fs.Read($buf, 0, 8) } finally { $fs.Dispose() }
  if ($n -ne 8) { return $false }
  for ($k = 0; $k -lt 8; $k++) { if ($buf[$k] -ne $sig[$k]) { return $false } }
  return $true
}

if ($PSCmdlet.ParameterSetName -eq 'Mark') {
  $max = [long]0
  foreach ($f in Get-Captures) { if ($f.LastWriteTimeUtc.Ticks -gt $max) { $max = $f.LastWriteTimeUtc.Ticks } }
  Say "MARK $max"
  exit 0
}

# Where this frame goes.
if ($PSCmdlet.ParameterSetName -eq 'Job') {
  try {
    $r = Invoke-WebRequest -Uri $State -UseBasicParsing -TimeoutSec 10
    $s = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json
  } catch { Fail "can't read ${State}: $($_.Exception.Message)" }
  if (-not $s.job -or $s.job.id -ne $Job) { Fail "job $Job is not the current StudioShot job" }
  $outputs = @($s.job.outputs)
  if ($I -lt 1 -or $I -gt $outputs.Count) { Fail "-I must be 1..$($outputs.Count) for job $Job (call /resolve first)" }
  $dest = [string] $outputs[$I - 1]
} else {
  $dest = [IO.Path]::GetFullPath($Out)
}
$dir = [IO.Path]::GetDirectoryName($dest)
if (-not [IO.Directory]::Exists($dir)) { Fail "output folder does not exist: $dir" }

# Exactly one capture newer than the mark. Studio writes it during screen_capture; allow a
# short grace period for it to land, and for its size to settle before reading it.
$deadline = [DateTime]::UtcNow.AddMilliseconds($WaitMs)
while ($true) {
  $new = @(Get-Captures | Where-Object { $_.LastWriteTimeUtc.Ticks -gt $Since })
  if ($new.Count -gt 1) { Fail "$($new.Count) new captures since MARK ${Since} ($(($new | ForEach-Object Name) -join ', ')) - not guessing which is this frame" }
  if ($new.Count -eq 1) {
    $len = $new[0].Length
    Start-Sleep -Milliseconds 150
    $again = Get-Item -LiteralPath $new[0].FullName -Force
    if ($len -gt 0 -and $again.Length -eq $len) { break }
  }
  if ([DateTime]::UtcNow -ge $deadline) {
    if ($new.Count -eq 0) { Fail "no new capture since MARK $Since in $Cache (did screen_capture run?)" }
    Fail "capture $($new[0].Name) is still being written"
  }
  Start-Sleep -Milliseconds 200
}

$src = Get-Item -LiteralPath $new[0].FullName -Force
if (-not (Test-Png $src.FullName)) { Fail "$($src.Name) is not a PNG" }
[IO.File]::Copy($src.FullName, $dest, $true)
if ((New-Object IO.FileInfo $dest).Length -ne $src.Length) { Fail "copy of $($src.Name) to $dest is incomplete" }
Say "SAVED $dest"
Say "MARK $($src.LastWriteTimeUtc.Ticks)"
exit 0
