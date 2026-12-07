# Установка бота на этот компьютер: пакеты, первая настройка (config.json), автозагрузка, запуск.
# Запуск: двойной клик по windows\setup.cmd
param([switch]$NoStart)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$proj = Split-Path -Parent $PSScriptRoot
Set-Location $proj

if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Write-Host "Нужен Node.js: https://nodejs.org (кнопка LTS). Установи и запусти setup.cmd снова."
  exit 1
}

# Сначала остановить работающего бота: иначе esbuild.exe занят и npm ci падает (EPERM).
& (Join-Path $PSScriptRoot "stop.ps1") -Quiet
Write-Host "Ставлю пакеты (1–2 минуты)..."
npm ci --no-audit --no-fund
if ($LASTEXITCODE -ne 0) { throw "npm ci не удался" }

if (-not (Test-Path (Join-Path $proj "config.json"))) {
  npm run setup
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path (Join-Path $proj "config.json"))) { throw "Настройка не завершена. Запусти setup.cmd снова." }
}

$startup = [Environment]::GetFolderPath("Startup")
$vbs = Join-Path $startup "zagruzchik-sborok-bot.vbs"
$cmd = Join-Path $PSScriptRoot "run-bot.cmd"
$line = 'CreateObject("WScript.Shell").Run """' + $cmd + '""", 0, False'
Set-Content -Path $vbs -Value $line -Encoding Unicode
Write-Host "Автозагрузка: $vbs"

if (-not $NoStart) {
  Remove-Item (Join-Path $PSScriptRoot "stop.flag") -ErrorAction SilentlyContinue
  Start-Process wscript.exe -ArgumentList "`"$vbs`""
  Write-Host "Готово: бот запущен и будет стартовать сам при включении компьютера. Журнал: $proj\bot.log"
}
