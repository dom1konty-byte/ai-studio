# Обновить бота до последней версии из GitHub и перезапустить.
$ErrorActionPreference = "Stop"
$proj = Split-Path -Parent $PSScriptRoot
Set-Location $proj
git pull
# Сначала остановить работающего бота: иначе esbuild.exe занят и npm ci падает (EPERM).
& (Join-Path $PSScriptRoot "stop.ps1") -Quiet
npm ci --no-audit --no-fund
Remove-Item (Join-Path $PSScriptRoot "stop.flag") -ErrorAction SilentlyContinue
Start-Process wscript.exe -ArgumentList "`"$(Join-Path ([Environment]::GetFolderPath('Startup')) 'zagruzchik-sborok-bot.vbs')`""
Write-Host "Бот обновлён и перезапущен."
