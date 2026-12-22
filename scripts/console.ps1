. (Join-Path $PSScriptRoot 'lib.ps1')
# Общая консоль AquaGrief. Работает только на этом компьютере: обменивается файлами со служебным окном, портов не открывает.
$AdminLog = Join-Path $LogDir 'admin-actions.log'
$Names = @{ lobby = 'Lobby'; grief = 'Grief'; velocity = 'Velocity' }
function Write-AdminLog([string]$t) {
    # пароли в журнал не попадают
    if ($t -match '(?i)\b(pass|password|changepass\w*|forcechangepassword|forceregister|register|reg|login)\b') { $t = (($t -split '\s+')[0..1] -join ' ') + ' ***' }
    New-Dir $LogDir; [IO.File]::AppendAllText($AdminLog, ('{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), [Environment]::UserName, $t) + "`r`n", $Utf8)
}
function Test-Online([string]$Id) { $s = Read-State; $s -and $s.components.$Id.status -eq 'online' }
function Send-Command([string]$Id, [string]$Text) {
    # возвращает ответ сервера, появившийся в логе после команды
    $f = Join-Path $LogDir "$Id-console.log"; $pos = if ([IO.File]::Exists($f)) { (New-Object IO.FileInfo $f).Length } else { 0 }
    Send-Request @{ action = 'command'; target = $Id; text = $Text }
    @{ File = $f; Pos = $pos; Id = $Id }
}
function Read-Reply($Mark) {
    if (-not [IO.File]::Exists($Mark.File)) { return '' }
    $s = New-Object IO.FileStream $Mark.File, 'Open', 'Read', 'ReadWrite,Delete'
    try { if ($s.Length -lt $Mark.Pos) { return '' }; [void]$s.Seek($Mark.Pos, 'Begin'); (New-Object IO.StreamReader $s, $Utf8).ReadToEnd().TrimEnd() } finally { $s.Dispose() }
}
function Invoke-On([string[]]$Ids, [string]$Text) {
    if ($Text -match '^(minecraft:|bukkit:|spigot:)?(stop|end|shutdown|restart)\b') { Say-Warn 'Для остановки введите stop без имени сервера: миры сохранятся в правильном порядке.'; return }
    $marks = @()
    foreach ($id in $Ids) {
        if (Test-Online $id) { $marks += Send-Command $id $Text; Write-AdminLog "$id $Text" }
        else { Say-Warn "$($Names[$id]): сейчас недоступен, команда НЕ выполнена. Проверьте: status"; Write-AdminLog "$id $Text -> НЕ ВЫПОЛНЕНО, сервер недоступен" }
    }
    if (-not $marks.Count) { return }
    Start-Sleep -Milliseconds 1800
    foreach ($m in $marks) { $r = Read-Reply $m; if ($Ids.Count -gt 1) { Say "--- $($Names[$m.Id]) ---" 'White' }; if ($r) { Say $r 'DarkGray' } else { Say '(ответа пока нет, смотрите: log)' 'DarkGray' } }
}
function Read-Json([string]$Path) { try { if ([IO.File]::Exists($Path)) { , @(Read-TextFile $Path | ConvertFrom-Json | ForEach-Object { $_ }) } else { , @() } } catch { , @() } }
function Get-Op([string]$Id, [string]$Nick) { (Read-Json (Join-Path $Root "$($Names[$Id])/ops.json")) | Where-Object { "$($_.name)" -ieq $Nick } | Select-Object -First 1 }
function Resolve-Nick([string]$Nick) {
    # UUID без лицензии зависит от регистра букв, поэтому берём ник так, как игрок записан на сервере
    foreach ($f in 'Lobby/usercache.json', 'Grief/usercache.json', 'Lobby/ops.json', 'Grief/ops.json') {
        $u = (Read-Json (Join-Path $Root $f)) | Where-Object { "$($_.name)" -ieq $Nick } | Select-Object -First 1
        if ($u) { return @{ Name = "$($u.name)"; Known = $true } }
    }
    @{ Name = $Nick; Known = $false }
}
function Set-Op([string]$Nick, [bool]$Give) {
    if ($Nick -notmatch '^[A-Za-z0-9_]{2,16}$') { Say-Warn 'Ник: латинские буквы, цифры и _, от 2 до 16 знаков.'; return }
    $who = Resolve-Nick $Nick; $n = $who.Name; $verb = if ($Give) { 'op' } else { 'deop' }
    if ($Give -and -not $who.Known) {
        Say-Warn "Игрок $n ещё ни разу не заходил. Проверьте ник вместе с большими и маленькими буквами."
        if ("$(Read-Host '  Всё равно выдать права? (y/n)')".Trim().ToLower() -notin 'y', 'yes', 'д', 'да') { return }
    }
    foreach ($id in 'lobby', 'grief') {
        if (Test-Online $id) { [void](Send-Command $id "$verb $n") }
        else {
            # сервер выключен или ещё запускается: команда выполнится сама, как только он будет готов
            [IO.File]::AppendAllText((Join-Path $StateDir "pending-$id.txt"), "$verb $n`n", $Utf8)
        }
    }
    $done = @{}; $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($done.Count -lt 2 -and $sw.Elapsed.TotalSeconds -lt 8) {
        foreach ($id in 'lobby', 'grief') { if (-not $done[$id] -and [bool](Get-Op $id $n) -eq $Give) { $done[$id] = $true } }
        if ($done.Count -lt 2) { Start-Sleep -Milliseconds 300 }
    }
    foreach ($id in 'lobby', 'grief') {
        if ($done[$id]) { Say-Ok "$($Names[$id]): $(if ($Give) { "$n получил(а) OP" } else { "у $n нет OP" })"; Write-AdminLog "$verb $n -> ${id}: выполнено" }
        elseif (-not (Test-Online $id)) { Say-Warn "$($Names[$id]): недоступен. Команда $verb запомнена и выполнится при его запуске."; Write-AdminLog "$verb $n -> ${id}: отложено до запуска" }
        else { Say-Err "$($Names[$id]): не подтвердил команду. Введите: log $id"; Write-AdminLog "$verb $n -> ${id}: НЕ ПОДТВЕРЖДЕНО" }
    }
    if ($Give) {
        $a = Get-Op 'lobby' $n; $b = Get-Op 'grief' $n
        if ($a -and $b -and "$($a.uuid)" -ne "$($b.uuid)") { Say-Err "UUID у $n различается (Lobby $($a.uuid), Grief $($b.uuid)). Пусть игрок зайдёт на оба сервера, затем: deop $n и снова op $n" }
    } else { Say '  Донат-группы не тронуты. Если раньше выдавалась группа admin: grief lp user НИК parent remove admin' 'DarkGray' }
}
function Show-State {
    $s = Read-State; if (-not $s) { Say-Err 'Состояние неизвестно.'; return }
    foreach ($c in $Components) {
        $x = $s.components.($c.Id); $on = $x.status -eq 'online'; $tcp = $on -and (Test-Tcp $c.Port)
        $t = if (-not $on) { "$($x.status)".ToUpper() } elseif ($tcp) { 'ONLINE' } else { 'НЕ ОТВЕЧАЕТ НА ПОРТУ' }
        Say ('  {0,-11}{1,-22} порт {2}  PID {3}' -f $c.Title, $t, $c.Port, $x.pid) $(if ($tcp) { 'Green' } else { 'Red' })
    }
    foreach ($id in 'lobby', 'grief') { $p = Join-Path $StateDir "pending-$id.txt"; if ([IO.File]::Exists($p)) { Say-Warn "Ждут запуска $($Names[$id]): $(((Read-TextFile $p).Trim() -split "`n") -join '; ')" } }
    foreach ($w in @($s.warnings)) { if ($w) { Say-Warn $w } }
}
function Show-Help {
    Say '  op НИК              полный OP на Lobby и Grief'
    Say '  deop НИК            снять OP на Lobby и Grief (донат остаётся)'
    Say '  all КОМАНДА         выполнить на Lobby и Grief'
    Say '  lobby КОМАНДА       только Lobby'
    Say '  grief КОМАНДА       только Grief'
    Say '  velocity КОМАНДА    только Velocity'
    Say '  status              состояние серверов'
    Say '  log lobby|grief|velocity   последние строки лога'
    Say '  stop                сохранить миры и выключить всё'
    Say '  exit                закрыть консоль, серверы продолжат работать'
    Say '  Все команды: COMMANDS_RU.md'
}

Say 'AquaGrief: общая консоль' 'Cyan'
if (-not (Test-Supervisor)) { Say-Err 'Сервер не запущен. Сначала START.bat'; exit 1 }
Show-Help
while ($true) {
    $l = "$(Read-Host 'aquagrief')".Trim(); if (-not $l) { if ([Console]::IsInputRedirected) { exit 0 }; continue }
    $w, $rest = $l.TrimStart('/') -split '\s+', 2; $rest = "$rest".Trim().TrimStart('/'); $w = $w.ToLower()
    if ($w -in 'exit', 'quit', 'выход') { exit 0 }
    if ($w -in 'help', '?', 'помощь') { Show-Help; continue }
    if (-not (Test-Supervisor)) { Say-Err 'Сервер остановлен.'; exit 1 }
    switch ($w) {
        'status' { Show-State }
        'stop' { Write-AdminLog 'stop'; & (Join-Path $PSScriptRoot 'stop.ps1'); exit $LASTEXITCODE }
        'log' { if ($rest -in 'lobby', 'grief', 'velocity') { Show-LogTail $rest 40 } else { Say-Warn 'Напишите: log grief, log lobby или log velocity' } }
        { $_ -in 'op', 'deop' } { if ($rest) { Set-Op $rest ($w -eq 'op') } else { Say-Warn "Напишите: $w НИК" } }
        { $_ -in 'all', 'lobby', 'grief', 'velocity' } {
            if (-not $rest) { Say-Warn "Напишите: $w КОМАНДА"; break }
            $ids = if ($w -eq 'all') { 'lobby', 'grief' } else { , $w }
            # op и deop всегда выдаются сразу на оба сервера, если явно не указан один из них
            if ($w -eq 'all' -and $rest -match '^(op|deop)\s+(\S+)$') { Set-Op $Matches[2] ($Matches[1] -eq 'op') } else { Invoke-On $ids $rest }
        }
        default { Say-Warn "Не знаю команду «$w». Для сервера начните с lobby, grief, velocity или all. Список: help" }
    }
}
