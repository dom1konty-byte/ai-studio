# Остановить бота (до следующего включения компьютера или windows\start.cmd).
# Останавливает цикл run-bot.cmd и все процессы бота (node, esbuild) этого проекта,
# чтобы npm ci мог заменить node_modules (иначе EPERM на esbuild.exe).
param([switch]$Quiet)
$proj = Split-Path -Parent $PSScriptRoot
New-Item -ItemType File -Force -Path (Join-Path $PSScriptRoot "stop.flag") | Out-Null
$procs = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
  $cl = [string]$_.CommandLine; $ep = [string]$_.ExecutablePath
  (($_.Name -eq "node.exe") -and $cl -match "zagruzchik-sborok") -or
  (($_.Name -eq "esbuild.exe") -and ($ep -like "$proj*" -or $cl -match "zagruzchik-sborok")) -or
  (($_.Name -eq "cmd.exe") -and $cl -match "zagruzchik-sborok.windows.run-bot\.cmd")
}
foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
if ($procs) { Start-Sleep -Seconds 2 }
Remove-Item (Join-Path $proj "bot.pid") -ErrorAction SilentlyContinue
if (-not $Quiet) { Write-Host "Бот остановлен." }
