. (Join-Path $PSScriptRoot 'lib.ps1')
Say 'AquaGrief: остановка' 'Cyan'
if (Test-Supervisor) {
    Send-Request @{ action = 'stop' }
    Say 'Закрываю вход игрокам, сохраняю миры. Подождите, не выключайте компьютер...' 'White'
    $shown = @{}; $asked = $false
    while (Test-Supervisor) {
        $s = Read-State
        if ($s) {
            foreach ($c in $Components) { if ($c.Id -ne 'pack' -and $s.components.($c.Id).status -eq 'offline' -and -not $shown[$c.Id]) { $shown[$c.Id] = 1; Say-Ok "$($c.Title) остановлен" } }
            if ($s.phase -eq 'hung' -and -not $asked) {
                $asked = $true; Say ''; Say-Warn "Не отвечает: $($s.message). Возможно, сервер ещё сохраняет мир."
                Say '  Принудительное завершение может потерять последние изменения мира. Будут закрыты только серверы AquaGrief.'
                if ("$(Read-Host '  Завершить принудительно? (y/n, n = ждать дальше)')".Trim().ToLower() -in 'y', 'yes', 'д', 'да') { Send-Request @{ action = 'force' } } else { Say '  Жду дальше. Чтобы спросить снова, запустите STOP.bat ещё раз.' }
            }
        }
        Start-Sleep -Milliseconds 400
    }
    $s = Read-State
    if (-not $s -or $s.phase -notin 'stopped', 'failed') { Say-Warn 'Служебный процесс закрылся раньше времени. Запустите STOP.bat ещё раз.'; exit 1 }
    foreach ($c in $Components) { if ($c.Id -ne 'pack' -and -not $shown[$c.Id]) { Say-Ok "$($c.Title) остановлен" } }
    $bad = @($s.unclean | Where-Object { $_ }); Say ''
    if ($bad.Count) { Say-Warn "AquaGrief остановлен, но некорректно завершились: $($bad -join ', '). Последние изменения мира могли потеряться, проверьте logs." }
    else { Say 'AquaGrief остановлен. Миры сохранены, компьютер можно выключать.' 'Green' }
    exit 0
}
$o = @(Get-Orphans)
if (-not $o.Count) { Say 'AquaGrief не запущен.' 'Yellow'; exit 0 }
# Служебное окно закрыли вручную: серверы живы, но команду им передать нельзя. Посылаем Ctrl+C: Java сама сохраняет мир и выходит.
Say-Warn 'Служебное окно было закрыто. Останавливаю серверы сигналом Ctrl+C.'
$ps = (Get-Process -Id $PID).Path
foreach ($g in @('velocity'), @('grief', 'lobby'), @('pack')) {
    $cur = @($o | Where-Object { $g -contains $_.Id }); if (-not $cur.Count) { continue }
    foreach ($x in $cur) {
        if ($OnWindows) { Start-Process -FilePath $ps -WindowStyle Hidden -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot 'ctrlc.ps1')`" $($x.Pid)" } else { & kill -INT $x.Pid }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (@(Get-Orphans | Where-Object { $g -contains $_.Id }).Count -and $sw.Elapsed.TotalSeconds -lt 180) { Start-Sleep -Milliseconds 400 }
    foreach ($x in @(Get-Orphans | Where-Object { $g -contains $_.Id })) {
        Say-Warn "$($x.Id) (PID $($x.Pid)) не завершился."
        if ("$(Read-Host '  Завершить принудительно? Возможна потеря последних изменений (y/n)')".Trim().ToLower() -in 'y', 'yes', 'д', 'да') { Stop-Process -Id $x.Pid -Force } 
    }
}
if (@(Get-Orphans).Count) { Say-Err 'Часть серверов ещё работает. Запустите STOP.bat позже.'; exit 1 }
Say 'AquaGrief остановлен.' 'Green'; exit 0
