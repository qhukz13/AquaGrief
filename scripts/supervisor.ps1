# Владеет процессами серверов: запускает по порядку, проверяет готовность, передаёт команды, останавливает.
. (Join-Path $PSScriptRoot 'lib.ps1')
New-Dir $StateDir; New-Dir $ReqDir; New-Dir $LogDir
try { $lock = [IO.File]::Open($LockFile, 'OpenOrCreate', 'ReadWrite', 'None') } catch { Say 'AquaGrief уже запущен.'; exit 3 }
try { $Host.UI.RawUI.WindowTitle = 'AquaGrief: НЕ ЗАКРЫВАЙТЕ ЭТО ОКНО. Остановка: STOP.bat' } catch { }
Say 'AquaGrief: служебное окно. Не закрывайте его. Для остановки запустите STOP.bat.' 'Yellow'
foreach ($f in [IO.Directory]::GetFiles($ReqDir)) { [IO.File]::Delete($f) }

$settings = Get-Settings; $plan = Get-RamPlan $settings (Get-MemoryMb)
$me = [Diagnostics.Process]::GetCurrentProcess()
$run = @{}; $state = [ordered]@{ pid = $PID; phase = 'starting'; message = ''; step = ''; mcVersion = ''; velocityVersion = ''; warnings = @(); failed = ''; unclean = @(); components = [ordered]@{} }
foreach ($c in $Components) { $state.components[$c.Id] = [ordered]@{ status = 'waiting'; pid = 0; ticks = 0 } }
$logFile = Join-Path $LogDir 'launcher.log'
function Note([string]$t) { $l = '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $t; Say $l; [IO.File]::AppendAllText($logFile, $l + "`r`n", $Utf8) }
function Save-State { Write-Atomic $StateFile ($state | ConvertTo-Json -Depth 5) }

function Get-Arguments($c) {
    $enc = '-Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8 -Dstdin.encoding=UTF-8'
    if ($c.Id -eq 'pack') { return "-Xmx64m -m jdk.httpserver -b $(if (Test-Public $settings) { '0.0.0.0' } else { '127.0.0.1' }) -p $($c.Port) -d `"$(Join-Path $Root (Join-Path 'Velocity' 'resourcepack'))`"" }
    $mb = $plan[$c.Id]; $ms = [Math]::Min($mb, [Math]::Max(256, [int]($mb / 2)))
    $base = "-Xms${ms}M -Xmx${mb}M $enc -Dterminal.jline=false -Dterminal.ansi=false -XX:+IgnoreUnrecognizedVMOptions --enable-native-access=ALL-UNNAMED -XX:+UseG1GC -XX:+ParallelRefProcEnabled"
    if ($c.Id -eq 'velocity') { return "$base -XX:G1HeapRegionSize=4M -XX:MaxInlineLevel=15 -jar velocity.jar" }
    "$base --add-modules=jdk.incubator.vector -XX:MaxGCPauseMillis=200 -XX:+UnlockExperimentalVMOptions -XX:+DisableExplicitGC -XX:G1HeapWastePercent=5 -XX:G1MixedGCCountTarget=4 -XX:InitiatingHeapOccupancyPercent=15 -XX:G1MixedGCLiveThresholdPercent=90 -XX:SurvivorRatio=32 -XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1 -XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40 -XX:G1HeapRegionSize=8M -XX:G1ReservePercent=20 -jar server.jar --nogui --nojline"
}
function Start-Component($c) {
    $java = Find-Java $settings $c.Id $c.Java
    if (-not $java) { throw "Не найдена Java $($c.Java)+ для $($c.Title)" }
    $log = Join-Path $LogDir "$($c.Id)-console.log"; $prev = Join-Path $LogDir "$($c.Id)-console.prev.log"
    if ([IO.File]::Exists($log)) { Move-Item -LiteralPath $log -Destination $prev -Force }
    $i = New-Object Diagnostics.ProcessStartInfo $java.Exe, (Get-Arguments $c)
    $i.WorkingDirectory = Join-Path $Root $c.Dir
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true
    $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
    foreach ($v in 'JAVA_TOOL_OPTIONS', '_JAVA_OPTIONS', 'JDK_JAVA_OPTIONS', 'CLASSPATH') { if ($i.EnvironmentVariables.ContainsKey($v)) { $i.EnvironmentVariables.Remove($v) } }
    try { [Console]::InputEncoding = $Utf8 } catch { }
    $p = [Diagnostics.Process]::Start($i)
    $out = New-Object IO.FileStream $log, 'Create', 'Write', 'ReadWrite,Delete', 1
    $errf = New-Object IO.FileStream (Join-Path $LogDir "$($c.Id)-errors.log"), 'Create', 'Write', 'ReadWrite,Delete', 1
    $run[$c.Id] = @{ P = $p; C = $c; Out = $out; Err = $errf; T1 = $p.StandardOutput.BaseStream.CopyToAsync($out, 4096); T2 = $p.StandardError.BaseStream.CopyToAsync($errf, 4096); Pos = 0L; Text = ''; Ready = $false; Primed = $false }
    $state.components[$c.Id].pid = $p.Id; $state.components[$c.Id].ticks = $p.StartTime.ToUniversalTime().Ticks; $state.components[$c.Id].status = 'starting'
    $state.step = $c.Title; Save-State; Note "$($c.Title): запущен, PID $($p.Id), Java $($java.Major) ($($java.Exe))"
}
function Read-NewLog($r) {
    $f = New-Object IO.FileStream (Join-Path $LogDir "$($r.C.Id)-console.log"), 'Open', 'Read', 'ReadWrite,Delete'
    try { [void]$f.Seek($r.Pos, 'Begin'); $n = [int][Math]::Min($f.Length - $r.Pos, 4MB); if ($n -le 0) { return }
        $b = New-Object byte[] $n; $k = $f.Read($b, 0, $n); $r.Pos += $k; $r.Text += $Utf8.GetString($b, 0, $k) } finally { $f.Dispose() }
    if ($r.Text.Length -gt 3MB) { $r.Text = $r.Text.Substring($r.Text.Length - 1MB) }
}
function Send-Line($r, [string]$Text) {
    # Windows PowerShell 5.1 может записать BOM в начало stdin; пустая первая строка забирает его на себя
    if (-not $r.Primed) { $r.Primed = $true; $Text = "`n" + $Text }
    $b = $Utf8.GetBytes($Text + "`n"); $s = $r.P.StandardInput.BaseStream; $s.Write($b, 0, $b.Length); $s.Flush()
}
function Get-FailHint([string]$t) {
    if ($t -match 'agree to the EULA') { return 'не принята EULA: запустите SETUP.bat' }
    if ($t -match 'FAILED TO BIND|Address already in use|already bound') { return 'порт занят другой программой' }
    if ($t -match 'UnsupportedClassVersionError') { return 'слишком старая Java, нужна Java 25' }
    if ($t -match 'OutOfMemoryError|Could not reserve enough space|insufficient memory') { return 'не хватает памяти: уменьшите RAM в server-settings.conf или закройте программы' }
    if ($t -match 'UnknownHostException|ConnectException|Failed to download|SocketTimeout') { return 'не удалось скачать файлы: проверьте интернет' }
    'подробности в логе'
}
function Wait-Ready($c) {
    $r = $run[$c.Id]; $limit = $c.Timeout; $n = 0
    if ($c.Id -ne 'pack' -and [int]::TryParse($settings.START_TIMEOUT_SEC, [ref]$n) -and $n -gt 0) { $limit = $n }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        Read-NewLog $r
        if ($r.P.HasExited) {
            Start-Sleep -Milliseconds 300; Read-NewLog $r
            $e = ''; try { $e = [IO.File]::ReadAllText((Join-Path $LogDir "$($c.Id)-errors.log")) } catch { }
            throw "$($c.Title) завершился во время запуска (код $($r.P.ExitCode)): $(Get-FailHint ($r.Text + $e))"
        }
        $done = if ($c.Id -eq 'pack') { $true } else { $r.Text -match 'Done \([\d.,]+ ?s\)' }
        if ($done -and $(if ($c.Id -eq 'pack') { Test-Tcp $c.Port } else { Test-Minecraft $c.Port })) { break }
        if ($sw.Elapsed.TotalSeconds -gt $limit) { throw "$($c.Title) не ответил за $limit сек: $(Get-FailHint $r.Text)" }
        if (Test-StopRequested) { throw 'Запуск отменён пользователем' }
        Start-Sleep -Milliseconds 400
    }
    if ($c.Id -eq 'pack') {
        $f = New-Object IO.FileInfo (Join-Path $Root 'Velocity/resourcepack/AquaGrief-ResourcePack.zip')
        $q = [Net.WebRequest]::Create("http://127.0.0.1:$($c.Port)/$($f.Name)"); $q.Timeout = 10000; $q.Proxy = $null; $a = $q.GetResponse(); $len = $a.ContentLength; $a.Close()
        if ($len -ne $f.Length) { throw 'Раздача ресурс-пака вернула неверный файл' }
    }
    if ($r.Text -match 'minecraft server version ([\d.]+)') { $state.mcVersion = $Matches[1] }
    if ($r.Text -match 'Booting up Velocity ([^\s.]+(?:\.[^\s.]+)*)') { $state.velocityVersion = $Matches[1].TrimEnd('.') }
    foreach ($m in [regex]::Matches($r.Text, "Could not load (?:plugin )?'(?:[^']*[\\/])?([^'\\/]+\.jar)'|Error occurred while enabling (\S+)")) {
        $w = "$($c.Title): не загрузился плагин " + $m.Groups[1].Value + $m.Groups[2].Value; if ($state.warnings -notcontains $w) { $state.warnings += $w }
    }
    Send-Pending $c
    $r.Ready = $true; $r.Text = ''; $state.components[$c.Id].status = 'online'; Save-State; Note ('{0}: готов за {1:N0} сек' -f $c.Title, $sw.Elapsed.TotalSeconds)
}
$script:StopFlag = $false; $script:ForceFlag = $false
function Send-Pending($c) {
    # op и deop, введённые, пока этот сервер был выключен
    $p = Join-Path $StateDir "pending-$($c.Id).txt"; if (-not [IO.File]::Exists($p)) { return }
    foreach ($l in (Read-TextFile $p) -split "`r?`n") { if ($l -match '^(op|deop) [A-Za-z0-9_]{2,16}$') { Send-Line $run[$c.Id] $l; Note "$($c.Title): выполнено отложенное: $l" } }
    [IO.File]::Delete($p)
}
function Read-Requests {
    foreach ($f in ([IO.Directory]::GetFiles($ReqDir, '*.json') | Sort-Object)) {
        try { $q = Read-TextFile $f | ConvertFrom-Json } catch { continue }
        [IO.File]::Delete($f)
        if ($q.action -eq 'stop') { $script:StopFlag = $true }
        elseif ($q.action -eq 'force') { $script:ForceFlag = $true }
        elseif ($q.action -eq 'command' -and $run.ContainsKey("$($q.target)") -and "$($q.target)" -ne 'pack' -and -not $run["$($q.target)"].P.HasExited) {
            $t = ("$($q.text)" -replace '[\r\n]+', ' ').Trim(); Send-Line $run["$($q.target)"] $t; Note "Команда для $($q.target): отправлена"
        }
    }
}
function Test-StopRequested { Read-Requests; $StopFlag }
function Stop-Group([string[]]$Ids, [int]$Seconds) {
    $live = @($Ids | Where-Object { $run.ContainsKey($_) -and -not $run[$_].P.HasExited })
    foreach ($id in $live) {
        $state.components[$id].status = 'stopping'
        try { if ($id -eq 'velocity') { Send-Line $run[$id] 'shutdown' } else { Send-Line $run[$id] 'save-all'; Send-Line $run[$id] 'stop' } } catch { Note "${id}: не удалось отправить команду остановки" }
    }
    Save-State; $sw = [Diagnostics.Stopwatch]::StartNew(); $warned = $false
    while ($true) {
        foreach ($id in $live) { if ($run[$id].P.HasExited -and $state.components[$id].status -ne 'offline') { $state.components[$id].status = 'offline'; if ($run[$id].P.ExitCode -ne 0 -and $state.unclean -notcontains $run[$id].C.Title) { $state.unclean += $run[$id].C.Title }; Save-State; Note "$($run[$id].C.Title): остановлен, код $($run[$id].P.ExitCode)" } }
        $left = @($live | Where-Object { -not $run[$_].P.HasExited }); if (-not $left.Count) { break }
        Read-Requests
        if ($sw.Elapsed.TotalSeconds -gt $Seconds) {
            if (-not $warned) { $warned = $true; $script:ForceFlag = $false; $state.phase = 'hung'; $state.message = ($left | ForEach-Object { $run[$_].C.Title }) -join ', '; Save-State; Note "Не отвечают: $($state.message)" }
            # только по явному согласию пользователя и только свои процессы
            if ($ForceFlag) { foreach ($id in $left) { Note "${id}: принудительное завершение PID $($run[$id].P.Id)"; $run[$id].P.Kill(); $state.unclean += $run[$id].C.Title }; $script:ForceFlag = $false }
        }
        Start-Sleep -Milliseconds 300
    }
    if ($warned) { $state.phase = 'stopping'; $state.message = ''; Save-State }
}
function Stop-All {
    if ($state.phase -ne 'failed') { $state.phase = 'stopping' }; Save-State
    $n = 180; [void][int]::TryParse($settings.STOP_TIMEOUT_SEC, [ref]$n); if ($n -lt 10) { $n = 180 }
    $was = $state.phase
    Stop-Group @('velocity') 60; Stop-Group @('grief', 'lobby') $n
    if ($run.ContainsKey('pack') -and -not $run['pack'].P.HasExited) { $run['pack'].P.Kill(); [void]$run['pack'].P.WaitForExit(5000) }
    foreach ($r in $run.Values) { try { [void][Threading.Tasks.Task]::WaitAll(@($r.T1, $r.T2), 3000) } catch { }; $r.Out.Dispose(); $r.Err.Dispose() }
    foreach ($id in @($state.components.Keys)) { $state.components[$id].status = 'offline'; $state.components[$id].pid = 0 }
    $state.phase = if ($was -eq 'failed') { 'failed' } else { 'stopped' }; Save-State; Note "Состояние: $($state.phase)"
}

$code = 0
try {
    Save-State; Note '=== Запуск AquaGrief ==='
    foreach ($c in $Components) {
        Start-Component $c; Wait-Ready $c
        if ($c.Id -eq 'grief') { $w = Update-ResourcePack; if ($w) { $state.warnings += $w; Save-State; Note $w } else { Note 'Ресурс-пак собран вместе с моделями мобов' } }
    }
    $state.phase = 'running'; $state.step = ''; Save-State; Note 'Все серверы готовы'
    while (-not (Test-StopRequested)) {
        foreach ($id in @($run.Keys)) {
            if ($run[$id].P.HasExited -and $state.components[$id].status -eq 'online') {
                $state.components[$id].status = 'crashed'; $state.unclean += $run[$id].C.Title; $state.warnings += "$($run[$id].C.Title) остановился сам (код $($run[$id].P.ExitCode)). Запустите STOP.bat, затем START.bat"; Save-State; Note $state.warnings[-1]
            }
        }
        Start-Sleep -Milliseconds 500
    }
} catch {
    $code = 1; $state.phase = 'failed'; $state.failed = $state.step; $state.message = $_.Exception.Message; Note "СБОЙ: $($state.message)"; Save-State
} finally {
    try { Stop-All } catch { Note "Ошибка остановки: $($_.Exception.Message)" }
    $lock.Dispose()
}
exit $code
