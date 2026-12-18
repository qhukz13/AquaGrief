. (Join-Path $PSScriptRoot 'lib.ps1')
Say 'AquaGrief: команды серверу' 'Cyan'
if (-not (Test-Supervisor)) { Say-Err 'Сервер не запущен. Сначала START.bat'; exit 1 }
Say 'Формат: grief <команда>   или   lobby <команда>   или   velocity <команда>. Пустая строка = выход.'
Say 'Пример (назначить администратора): grief lp user НИК parent set admin' 'White'
while ($true) {
    $l = "$(Read-Host 'команда')".Trim(); if (-not $l) { exit 0 }
    if ($l -notmatch '^(grief|lobby|velocity)\s+/?(.+)$') { Say-Warn 'Начните со слова grief, lobby или velocity.'; continue }
    $id = $Matches[1].ToLower(); $t = $Matches[2]
    if ($t -match '^(stop|end|shutdown|restart)\b') { Say-Warn 'Для остановки используйте STOP.bat'; continue }
    if (-not (Test-Supervisor)) { Say-Err 'Сервер остановлен.'; exit 1 }
    $f = Join-Path $LogDir "$id-console.log"; $pos = (New-Object IO.FileInfo $f).Length
    Send-Request @{ action = 'command'; target = $id; text = $t }; Start-Sleep -Milliseconds 1800
    $s = New-Object IO.FileStream $f, 'Open', 'Read', 'ReadWrite,Delete'
    try { [void]$s.Seek($pos, 'Begin'); $r = (New-Object IO.StreamReader $s, $Utf8).ReadToEnd().TrimEnd() } finally { $s.Dispose() }
    if ($r) { Say $r 'DarkGray' } else { Say '(ответа пока нет, смотрите лог)' 'DarkGray' }
}
