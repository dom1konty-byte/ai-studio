# Большие файлы (больше 50 МБ): спросить api_id и api_hash, дописать в config.json, перезапустить бота.
# Запуск: двойной клик по windows\big-files.cmd
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$proj = Split-Path -Parent $PSScriptRoot
Set-Location $proj

if (-not (Test-Path (Join-Path $proj "config.json"))) {
  Write-Host "Нет config.json. Сначала запусти windows\setup.cmd."
  exit 1
}
npm run big-files
if ($LASTEXITCODE -ne 0) {
  Write-Host "Настройка не завершена, бот не перезапускался. Запусти big-files.cmd снова."
  exit 1
}

& (Join-Path $PSScriptRoot "stop.ps1") -Quiet
Remove-Item (Join-Path $PSScriptRoot "stop.flag") -ErrorAction SilentlyContinue
Start-Process wscript.exe -ArgumentList "`"$(Join-Path ([Environment]::GetFolderPath('Startup')) 'zagruzchik-sborok-bot.vbs')`""
Write-Host "Бот перезапущен. Теперь файлы до 1 ГБ будут приходить."
