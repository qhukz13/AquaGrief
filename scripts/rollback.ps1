param([string]$Root, [switch]$Yes)
# Откат последнего обновления AquaGrief. Не зависит от других скриптов: их версии тоже откатываются.
# Миры, игроки, валюта и базы не заменяются. Права, ключи и спавн возвращает сам плагин AquaGriefRewards при следующем запуске Grief.
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
$Utf8 = New-Object Text.UTF8Encoding $false
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$Root = [IO.Path]::GetFullPath($Root)
# эти файлы нужны, чтобы вернуть права и собрать логи, поэтому остаются
$Stay = '^Grief/plugins/AquaGriefRewards(\.jar$|/)|^(ROLLBACK|COLLECT-LOGS)\.bat$|^scripts/(rollback|collect-logs)\.ps1$'
function Say([string]$t, [string]$c = 'Gray') { Write-Host $t -ForegroundColor $c }
function Log([string]$t) { $d = Join-Path $Root 'logs'; [void][IO.Directory]::CreateDirectory($d); [IO.File]::AppendAllText((Join-Path $d 'update.log'), ('{0:yyyy-MM-dd HH:mm:ss} откат: {1}' -f (Get-Date), $t) + "`r`n", $Utf8) }
function New-Parent([string]$p) { [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p)) }
function Read-Json([string]$p) { [IO.File]::ReadAllText($p, $Utf8) | ConvertFrom-Json }
function Get-Sha([string]$p) { $h = [Security.Cryptography.SHA256]::Create(); $s = New-Object IO.FileStream $p, 'Open', 'Read', 'ReadWrite'; try { ([BitConverter]::ToString($h.ComputeHash($s)) -replace '-', '').ToLower() } finally { $s.Dispose(); $h.Dispose() } }
function Copy-Atomic([string]$From, [string]$To) { New-Parent $To; $t = "$To.new~"; [IO.File]::Copy($From, $t, $true); Move-Item -LiteralPath $t -Destination $To -Force }
function Test-Locked([string]$p) { if (-not [IO.File]::Exists($p)) { return $false }; try { (New-Object IO.FileStream $p, 'Open', 'ReadWrite', 'None').Dispose(); $false } catch [UnauthorizedAccessException] { $false } catch { $true } }
function Test-Inside([string]$p) { $p -and -not [IO.Path]::IsPathRooted($p) -and $p -notmatch '(^|[\\/])\.\.([\\/]|$)' }

try {
    Say 'AquaGrief: откат обновления' 'Cyan'; Say "Сервер: $Root"
    foreach ($f in 'runtime/state/supervisor.lock', 'Grief/plugins/LuckPerms.jar', 'Lobby/plugins/DeluxeMenus.jar') { if (Test-Locked (Join-Path $Root $f)) { throw 'Сервер работает. Сначала запустите STOP.bat и дождитесь конца.' } }
    $rel = Join-Path $Root 'scripts/release.json'; $info = if ([IO.File]::Exists($rel)) { Read-Json $rel } else { $null }
    $all = Join-Path $Root 'backups'; $dirs = @(); if ([IO.Directory]::Exists($all)) { $dirs = @([IO.Directory]::GetDirectories($all) | Where-Object { [IO.Path]::GetFileName($_) -match '^(offline|update)-' -and -not [IO.File]::Exists((Join-Path $_ 'rollback-done.json')) } | Sort-Object { ([IO.Path]::GetFileName($_) -replace '^.*(\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d)$', '$1') } -Descending) }
    # новые программы обновления записывают список сами, копия от старого UPDATE.bat разбирается по списку файлов выпуска
    $src = [ordered]@{}; $added = @(); $use = @()
    $withList = @($dirs | Where-Object { [IO.File]::Exists((Join-Path $_ 'rollback.json')) })
    $old = @()
    if ($info) {
        $changed = @{}; foreach ($f in @($info.changed)) { $changed[$f.p] = $f.sha }
        # прерванное обновление оставляет несколько копий: самые первые файлы лежат в самой старой
        foreach ($d in $dirs[($dirs.Count - 1)..0]) {
            if (-not $d) { continue }
            if ($withList -contains $d -or [IO.Path]::GetFileName($d) -notlike 'update-*') { continue }
            $files = @([IO.Directory]::GetFiles($d, '*', 'AllDirectories') | ForEach-Object { $_.Substring($d.Length + 1).Replace('\', '/') } | Where-Object { $_ -notmatch '^(_new|before-rollback_[^/]*)/' })
            if (@($files | Where-Object { $changed.ContainsKey($_) -and $_ -notmatch '^(scripts|docs)/|^[A-Z-]+\.bat$' }).Count) { $old += , @{ Dir = $d; Files = $files } }
        }
    }
    if ($withList.Count -and (-not $old.Count -or [array]::IndexOf($dirs, $withList[0]) -lt [array]::IndexOf($dirs, $old[-1].Dir))) {
        $b = $withList[0]; $j = Read-Json (Join-Path $b 'rollback.json'); $use = @($b); $sub = if ([IO.Directory]::Exists((Join-Path $b 'old'))) { Join-Path $b 'old' } else { $b }
        foreach ($p in @($j.replaced)) { if (Test-Inside $p) { $src[$p] = Join-Path $sub $p } }
        $added = @($j.added | Where-Object { Test-Inside $_ })
    } elseif ($old.Count) {
        foreach ($o in $old) { $use += $o.Dir; foreach ($p in $o.Files) { if (-not $src.Contains($p)) { $src[$p] = Join-Path $o.Dir $p } } }
        foreach ($f in @($info.changed)) { if ($f.new -and (Test-Inside $f.p) -and -not $src.Contains($f.p)) { $c = Join-Path $Root $f.p; if ([IO.File]::Exists($c) -and (Get-Sha $c) -eq $f.sha) { $added += $f.p } } }
    } else { throw 'Нет копии для отката: обновление не устанавливалось или уже отменено.' }
    foreach ($p in @($src.Keys)) { if (-not [IO.File]::Exists($src[$p])) { throw "В резервной копии не хватает файла $p. Ничего не изменено." } }

    # прежняя сборка уже содержала плагин наград: отменяем только новые модераторские группы
    # если и прежняя версия была выпуском с release.json, права и спавн у неё те же, возвращаются только файлы
    $full = $src.Contains('scripts/release.json'); if ($full) { $Stay = '^$' }
    $scope = if ($full) { 'none' } elseif ($src.Contains('Grief/plugins/AquaGriefRewards.jar')) { 'staff' } else { 'all' }
    $back = @($src.Keys | Where-Object { $_ -notmatch $Stay }); $del = @($added | Where-Object { $_ -notmatch $Stay })
    Say "Копия: $($use -join ', ')"; Say "Вернутся прежние файлы: $($back.Count), удалятся новые: $($del.Count). Миры, игроки и валюта не меняются."
    if (-not $Yes -and "$(Read-Host 'Отменить обновление? (y/n)')".Trim().ToLower() -notin 'y', 'yes', 'д', 'да') { Say 'Отменено, ничего не изменено.'; exit 1 }
    Log "начат, копия $($use -join ', ')"
    # всё, что заменится или удалится, сначала сохраняем: там могут быть ваши правки после обновления
    $keep = Join-Path $use[0] ('before-rollback_{0:yyyy-MM-dd_HH-mm-ss}' -f (Get-Date))
    foreach ($p in $back + $del) { $c = Join-Path $Root $p; if ([IO.File]::Exists($c)) { $d = Join-Path $keep $p; New-Parent $d; [IO.File]::Copy($c, $d, $true) } }
    New-Parent (Join-Path $Root 'runtime/x'); [IO.File]::WriteAllText((Join-Path $Root 'runtime/update.pending'), "rollback $($use[0])", $Utf8)
    $rd = Join-Path $Root 'Grief/plugins/AquaGriefRewards'
    if (-not $full -and [IO.File]::Exists("$rd.jar")) { New-Parent (Join-Path $rd 'x'); [IO.File]::WriteAllText((Join-Path $rd 'rollback.pending'), $scope) }
    foreach ($p in $back) { Copy-Atomic $src[$p] (Join-Path $Root $p) }
    foreach ($p in $del) { $d = Join-Path $Root $p; if ([IO.File]::Exists($d)) { [IO.File]::Delete($d) } }
    foreach ($p in 'scripts/release.json', 'runtime/update.commit') { if ($full -and $p -eq 'scripts/release.json') { continue }; $d = Join-Path $Root $p; if ([IO.File]::Exists($d)) { [IO.File]::Delete($d) } }
    foreach ($d in $use) { [IO.File]::WriteAllText((Join-Path $d 'rollback-done.json'), (@{ time = "$(Get-Date -Format s)"; scope = $scope } | ConvertTo-Json), $Utf8) }
    [IO.File]::Delete((Join-Path $Root 'runtime/update.pending'))
    Log "готов: возвращено $($back.Count), удалено $($del.Count), права: $scope"
    Say 'Прежние файлы возвращены.' 'Green'; Say "Файлы, которые были до отката: $keep"
    if ($full) { Say 'Запустите START.bat.' 'White' } else {
        Say 'Теперь запустите START.bat: при запуске Grief сам вернёт права, старые ключи и спавн.' 'White'
        Say 'Что именно возвращено, будет в файле Grief\plugins\AquaGriefRewards\rollback-report.txt'
    }
    exit 0
} catch { Say "[ОШИБКА] $($_.Exception.Message)" 'Red'; try { Log "ошибка: $($_.Exception.Message)" } catch { }; exit 1 }
