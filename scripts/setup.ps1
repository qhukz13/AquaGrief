. (Join-Path $PSScriptRoot 'lib.ps1')
Say 'AquaGrief: первая настройка' 'Cyan'
Say 'Можно запускать повторно: готовые настройки и миры не изменятся.'
if (Test-Supervisor) { Say-Err 'Сервер сейчас работает. Сначала запустите STOP.bat.'; exit 1 }
if (Invoke-Checks -Full) { Say ''; Say 'Всё готово. Теперь запустите START.bat' 'Green'; exit 0 }
Say ''; Say-Err 'Настройка не закончена: исправьте ошибки выше и запустите SETUP.bat ещё раз.'; exit 1
