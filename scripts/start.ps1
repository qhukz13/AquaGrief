. (Join-Path $PSScriptRoot 'lib.ps1')
function Show-Status($s) {
    $on = { param($id) $x = $s.components.$id.status; if ($x -eq 'online') { 'ONLINE' } else { $x.ToUpper() } }
    $line = '=' * 40
    Say ''; Say $line 'Cyan'; Say '            AQUAGRIEF SERVER' 'White'; Say $line 'Cyan'; Say ''
    foreach ($c in 'velocity', 'lobby', 'grief') { $v = & $on $c; Say ('  {0,-10}{1}' -f (@{ velocity = 'Velocity:'; lobby = 'Lobby:'; grief = 'Grief:' }[$c]), $v) $(if ($v -eq 'ONLINE') { 'Green' } else { 'Red' }) }
    Say ''; Say "  Minecraft: $($s.mcVersion)" 'White'; Say ''; Say '  Подключение:' 'White'; Say '  localhost:25565' 'Cyan'; Say '  127.0.0.1:25565' 'Cyan'
    $cfg = Get-Settings
    if (Test-Public $cfg) {
        Say ''; Say '  Для друзей:' 'White'
        if ($cfg.PUBLIC_ADDRESS -and $cfg.PUBLIC_ADDRESS -ne 'auto') { Say "  $($cfg.PUBLIC_ADDRESS):25565" 'Cyan' }
        foreach ($a in @(Get-LocalAddresses)) { Say "  $($a.Ip):25565   ($($a.Name))" 'Cyan' }
        Say '  Не получается войти: README.txt, раздел "ИГРАТЬ С ДРУЗЬЯМИ"'
    }
    Say ''; Say $line 'Cyan'
    foreach ($w in @($s.warnings)) { if ($w) { Say-Warn $w } }
    Say ''; Say 'Это окно можно закрыть. Окно "AquaGrief: НЕ ЗАКРЫВАЙТЕ" должно остаться.'; Say 'Остановить сервер: STOP.bat     Отправить команду: CONSOLE.bat'
}
Say 'AquaGrief: запуск' 'Cyan'
if (Test-Supervisor) {
    $s = Read-State
    if ($s.phase -eq 'running') { Say 'Сервер уже запущен.' 'Yellow'; Show-Status $s; exit 0 }
    Say-Err "Сервер сейчас занят (состояние: $($s.phase)). Подождите или запустите STOP.bat."; exit 1
}
if (@(Get-Orphans).Count) { Say-Err 'Остались работающие серверы AquaGrief от прошлого запуска. Сначала запустите STOP.bat.'; exit 1 }
if ([IO.File]::Exists((Join-Path $Root 'runtime/update.pending'))) { Say-Err 'Обновление или откат прервались на середине, файлы от разных версий. Запустите UPDATE.bat, чтобы закончить, или ROLLBACK.bat, чтобы вернуть прежние.'; exit 1 }
if (-not [IO.File]::Exists((Join-Path $PSScriptRoot 'release.json'))) { Say-Err 'Обновление установилось не полностью. Запустите UPDATE.bat ещё раз.'; exit 1 }
if (-not (Invoke-Checks)) { Say ''; Say-Err 'Запуск отменён. Исправьте ошибки выше и попробуйте снова.'; exit 1 }

New-Dir $StateDir; if ([IO.File]::Exists($StateFile)) { [IO.File]::Delete($StateFile) }
$ps = (Get-Process -Id $PID).Path
$a = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'supervisor.ps1')`""
if ($OnWindows) { Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Minimized -WorkingDirectory $Root }
else { Start-Process -FilePath $ps -ArgumentList $a -WorkingDirectory $Root -RedirectStandardOutput (Join-Path $StateDir 'supervisor.out') }

Say ''; Say 'Запускаю серверы. Первый запуск занимает до 10-15 минут: докачиваются файлы Mojang и библиотеки.' 'White'
$shown = @{}; $sw = [Diagnostics.Stopwatch]::StartNew(); $tick = 0
while ($true) {
    Start-Sleep -Milliseconds 500; $s = Read-State
    if (-not $s) { if ($sw.Elapsed.TotalSeconds -gt 40) { Say-Err 'Служебный процесс не запустился. Проверьте антивирус и logs\launcher.log.'; exit 1 }; continue }
    foreach ($c in $Components) {
        $st = $s.components.($c.Id).status
        if ($st -in 'starting', 'online' -and $shown[$c.Id] -ne $st) { $shown[$c.Id] = $st; if ($st -eq 'online') { Say-Ok "$($c.Title) готов" } else { Say "  $($c.Title): запускается..." } ; $tick = [int]$sw.Elapsed.TotalSeconds }
    }
    if ($s.phase -eq 'running') { Show-Status $s; exit 0 }
    if ($s.phase -in 'failed', 'stopped' -and -not (Test-Supervisor)) {
        Say ''; Say-Err $(if ($s.message) { $s.message } else { 'Запуск прерван.' })
        $f = @($Components | Where-Object { $_.Title -eq $s.failed })[0]; if ($f) { Show-LogTail $f.Id }
        Say 'Серверы, которые успели запуститься, корректно остановлены. Помощь: docs\TROUBLESHOOTING.md'; exit 1
    }
    if ($s.phase -eq 'starting' -and -not (Test-Supervisor) -and $sw.Elapsed.TotalSeconds -gt 5) { Say-Err 'Служебное окно закрыто во время запуска. Запустите STOP.bat, затем START.bat.'; exit 1 }
    if ($sw.Elapsed.TotalSeconds - $tick -ge 30) { $tick = [int]$sw.Elapsed.TotalSeconds; Say ('  ...ждём {0}, прошло {1} сек. Лог: logs\' -f $s.step, $tick) 'DarkGray' }
}
