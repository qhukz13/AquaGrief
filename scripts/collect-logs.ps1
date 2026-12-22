param([string]$Root, [switch]$NoOpen)
# Собирает логи AquaGrief в один ZIP для разработчика. Ничего не отправляет и не меняет. Пароли, токены, ключи, IP и переписка скрываются.
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
$Utf8 = New-Object Text.UTF8Encoding $false
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$Root = [IO.Path]::GetFullPath($Root); $OnWin = $env:OS -eq 'Windows_NT'
$MaxBytes = 6MB
function Say([string]$t, [string]$c = 'Gray') { Write-Host $t -ForegroundColor $c }

# ---------- что скрываем ----------
$Exact = New-Object 'Collections.Generic.HashSet[string]'
function Add-Secret([string]$v) { $v = "$v".Trim().Trim('"', "'").Trim(); if ($v.Length -ge 6 -and $v -notmatch '^(true|false|null|none|changeme|password|localhost)$') { [void]$Exact.Add($v) } }
$sf = Join-Path $Root 'Velocity/forwarding.secret'; if ([IO.File]::Exists($sf)) { Add-Secret ([IO.File]::ReadAllText($sf)) }
$cfg = @('Lobby/server.properties', 'Grief/server.properties', 'Lobby/config/paper-global.yml', 'Grief/config/paper-global.yml', 'Velocity/velocity.toml')
foreach ($d in 'Lobby/plugins', 'Grief/plugins', 'Velocity/plugins') { $x = Join-Path $Root $d; if ([IO.Directory]::Exists($x)) { foreach ($p in [IO.Directory]::GetDirectories($x)) { foreach ($e in '*.yml', '*.toml', '*.conf', '*.properties') { foreach ($f in [IO.Directory]::GetFiles($p, $e)) { if ((New-Object IO.FileInfo $f).Length -lt 400KB) { $cfg += $f.Substring($Root.Length).TrimStart('\', '/') } } } } } }
foreach ($f in $cfg) {
    $p = Join-Path $Root $f; if (-not [IO.File]::Exists($p)) { continue }
    try { foreach ($m in [regex]::Matches([IO.File]::ReadAllText($p, $Utf8), '(?im)^[ \t]*["'']?[\w.-]*(password|passwd|secret|token|api-?key|webhook[\w-]*)["'']?[ \t]*[:=][ \t]*(\S[^\r\n#]*)')) { $v = $m.Groups[2].Value; if ($v -notmatch '[А-Яа-я&§%{\[ ]') { Add-Secret $v } } } catch { }
}
$O = [Text.RegularExpressions.RegexOptions]'IgnoreCase, Multiline, CultureInvariant'
$Rules = @(
    @('-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|\z)', '<ключ скрыт>'),
    @('https?://(\w+\.)?discord(app)?\.com/api/webhooks/\S+', '<webhook скрыт>'),
    @('\b(gh[pousr]_\w{16,}|github_pat_\w+|eyJ[\w-]{8,}\.[\w-]+\.[\w-]*|xox[abprs]-[\w-]+|[MNO][\w-]{22,27}\.[\w-]{6}\.[\w-]{27,})', '<токен скрыт>'),
    @('(://[^/\s:@]+):[^/\s@]+@', '$1:***@'),
    @('\b(authorization["'']?\s*[:=]\s*["'']?(bearer|basic)?|bearer)\s+[\w.~+/=-]{8,}', '$1 ***'),
    # вход, регистрация и личные сообщения: остаётся только имя команды
    @('(^|[\s>"''])(/(?:[\w-]+:)?(?:login|l|log|register|reg|changepassword|changepass|cp|unregister|2fa|totp|premium|email|msg|m|tell|w|whisper|pm|r|reply|mail|ac|sc|helpop|report))(?=\s)[^\r\n]*', '$1$2 ***'),
    @('\b(forcechangepassword|forceregister|limboauth \w+)\b[^\r\n]*', '$1 ***'),
    # чат: Paper пишет его из потока Async Chat Thread
    @('(\[Async Chat Thread[^\]]*\][^:\r\n]*:|\[Not Secure\]|\[(?:SocialSpy|MSG|PM)\]).*', '$1 <сообщение скрыто>'),
    @('(["'']?[\w.-]*(?:password|passwd|pwd|secret|token|api-?key|credentials?|private-?key|пароль|токен)["'']?\s*[:=]\s*)("[^"\r\n]*"|''[^''\r\n]*''|[^\s,;}\]]+)', '$1***'),
    @('\b[\w.+-]+@[\w-]+(\.[\w-]+)+\b', '<почта скрыта>'),
    @('([A-Z]:[\\/]+Users[\\/]+|/home/|/Users/)[^\\/\r\n"'':]+', '$1***'),
    @('\b(?!127\.0\.0\.1\b|0\.0\.0\.0\b)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b(?=(:\d+)?(?![\w.-]))', '<IP скрыт>'),
    @('(?<![\w:])(?:[0-9a-f]{1,4}:){4,7}[0-9a-f]{1,4}(?![\w:])|(?<![\w:])(?:[0-9a-f]{1,4}:){1,6}:(?:[0-9a-f]{1,4}(?::[0-9a-f]{1,4})*)?(?![\w:])', '<IP скрыт>')
) | ForEach-Object { , @((New-Object Text.RegularExpressions.Regex $_[0], $O), $_[1]) }
$User = @([Environment]::UserName, $env:COMPUTERNAME) | Where-Object { "$_".Length -ge 4 -and $_ -notin 'root', 'user', 'admin', 'administrator', 'Администратор', 'Пользователь' }
function Hide([string]$t, [int]$Skip = 0) {
    foreach ($v in $Exact) { $t = $t.Replace($v, '***') }
    foreach ($r in $Rules[0..($Rules.Count - 1 - $Skip)]) { $t = $r[0].Replace($t, [string]$r[1]) }
    foreach ($u in $User) { $t = [regex]::Replace($t, '(?<![\w])' + [regex]::Escape($u) + '(?![\w])', '<пользователь>') }
    $t
}

# ---------- чтение ----------
function Read-Tail([string]$Path) {
    # сервер может работать: файл открывается без блокировки, от больших берётся конец
    $s = New-Object IO.FileStream $Path, 'Open', 'Read', 'ReadWrite,Delete'
    try {
        if ($Path -like '*.gz') { $m = New-Object IO.MemoryStream; $g = New-Object IO.Compression.GZipStream $s, ([IO.Compression.CompressionMode]::Decompress); $buf = New-Object byte[] 65536; while ($m.Length -lt 40MB -and ($n = $g.Read($buf, 0, $buf.Length)) -gt 0) { $m.Write($buf, 0, $n) }; $s.Dispose(); $s = $m }
        $cut = $s.Length -gt $MaxBytes; if ($cut) { [void]$s.Seek(-$MaxBytes, 'End') } else { [void]$s.Seek(0, 'Begin') }
        $t = (New-Object IO.StreamReader $s, $Utf8).ReadToEnd()
        if ($cut) { "[начало пропущено, файл слишком большой]`r`n" + $t.Substring([Math]::Max(0, $t.IndexOf("`n") + 1)) } else { $t }
    } finally { $s.Dispose() }
}
function Newest([string]$Dir, [string[]]$Mask, [int]$Count) { $x = Join-Path $Root $Dir; if (-not [IO.Directory]::Exists($x)) { return @() }; $l = @(foreach ($m in $Mask) { [IO.Directory]::GetFiles($x, $m) }); @($l | Select-Object -Unique | Sort-Object { [IO.File]::GetLastWriteTimeUtc($_) } -Descending | Select-Object -First $Count) }
function Sha([string]$p) { $h = [Security.Cryptography.SHA256]::Create(); $s = New-Object IO.FileStream $p, 'Open', 'Read', 'ReadWrite,Delete'; try { ([BitConverter]::ToString($h.ComputeHash($s)) -replace '-', '').ToLower() } finally { $s.Dispose(); $h.Dispose() } }

# ---------- сводка ----------
$sum = New-Object 'Collections.Generic.List[string]'
function Try-Add([string]$Name, [scriptblock]$Do) { try { $v = & $Do } catch { $v = "не удалось определить: $($_.Exception.Message)" }; if (@($v).Count -gt 1) { $sum.Add("${Name}:"); foreach ($x in $v) { $sum.Add("  $x") } } else { $sum.Add("${Name}: $v") } }
function Get-Summary {
    Try-Add 'Собрано' { Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz' }
    Try-Add 'Версия сборки' { $f = Join-Path $Root 'scripts/release.json'; if ([IO.File]::Exists($f)) { ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json).version } else { 'до v2026.12.22-beta.1 или после отката' } }
    Try-Add 'Коммит обновления' { $f = Join-Path $Root 'runtime/update.commit'; if ([IO.File]::Exists($f)) { [IO.File]::ReadAllText($f).Trim() } else { 'не записан' } }
    Try-Add 'Обновление прервано' { if ([IO.File]::Exists((Join-Path $Root 'runtime/update.pending'))) { 'ДА: ' + [IO.File]::ReadAllText((Join-Path $Root 'runtime/update.pending')) } else { 'нет' } }
    Try-Add 'Система' { if ($OnWin) { $o = Get-CimInstance Win32_OperatingSystem; "$($o.Caption) $($o.Version), память $([int]($o.TotalVisibleMemorySize / 1024)) МБ, свободно $([int]($o.FreePhysicalMemory / 1024)) МБ" } else { [Environment]::OSVersion.VersionString } }
    Try-Add 'PowerShell' { "$($PSVersionTable.PSVersion)" }
    Try-Add 'Свободно на диске' { '{0:N1} ГБ' -f ((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Root))).AvailableFreeSpace / 1GB) }
    Try-Add 'Путь' { "длина $($Root.Length), пробелы: $($Root.Contains(' ')), не латиница: $($Root -match '[^\x00-\x7F]')" }
    Try-Add 'Java' {
        $exe = if ($OnWin) { 'java.exe' } else { 'java' }; $c = @(); $rt = Join-Path $Root 'runtime'
        if ([IO.Directory]::Exists($rt)) { foreach ($d in [IO.Directory]::GetDirectories($rt)) { $x = Join-Path $d "bin/$exe"; if ([IO.File]::Exists($x)) { $c += $x } } }
        $g = Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($g) { $c += $g.Path }
        if (-not $c.Count) { 'не найдена' }
        foreach ($x in $c) {
            $i = New-Object Diagnostics.ProcessStartInfo $x, '-version'; $i.UseShellExecute = $false; $i.RedirectStandardError = $true; $i.RedirectStandardOutput = $true
            $p = [Diagnostics.Process]::Start($i); $e = $p.StandardError.ReadToEndAsync(); if (-not $p.WaitForExit(15000)) { $p.Kill(); "${x}: не ответила" } else { "${x}: $(($e.Result.Trim() -split "`r?`n") -join ' | ')" }
        }
    }
    Try-Add 'Состояние серверов' {
        $f = Join-Path $Root 'runtime/state/state.json'; if (-not [IO.File]::Exists($f)) { return 'ещё не запускались' }
        $s = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json; $on = $false; try { (New-Object IO.FileStream (Join-Path $Root 'runtime/state/supervisor.lock'), 'Open', 'ReadWrite', 'None').Dispose() } catch [IO.FileNotFoundException] { } catch { $on = $true }
        "фаза: $($s.phase), служебное окно: $(if ($on) { 'открыто' } else { 'закрыто' })"; foreach ($c in $s.components.PSObject.Properties) { "$($c.Name): $($c.Value.status)" }; foreach ($w in @($s.warnings)) { if ($w) { "предупреждение: $(Hide $w)" } }
    }
    Try-Add 'Порты заняты' { $l = @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | ForEach-Object { $_.Port }); $b = @(25565..25568 | Where-Object { $l -contains $_ }); if ($b.Count) { $b -join ', ' } else { 'нет' } }
    Try-Add 'Античит' { $f = Join-Path $Root 'Grief/plugins/GroundedGrim/punishments.yml'; if ([IO.File]::ReadAllText($f, $Utf8) -match '(?m)^\s*-\s*"?\d+:\d+ (ban|kick)\b') { 'штатный режим' } else { 'режим проверки, без банов' } }
    Try-Add 'JAR отличаются от выпуска' {
        $f = Join-Path $PSScriptRoot 'files.sha256'; $bad = @()
        foreach ($l in [IO.File]::ReadAllText($f, $Utf8) -split "`n") { if ($l -match '^([0-9a-f]{64})  (.+?)\s*$') { $h = $Matches[1]; $n = $Matches[2]; $p = Join-Path $Root $n; if (-not [IO.File]::Exists($p)) { $bad += "нет: $n" } elseif ((Sha $p) -ne $h) { $bad += "другой: $n" } } }
        if ($bad.Count) { $bad } else { 'нет' }
    }
    Try-Add 'Лишние плагины' { $k = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'files.sha256'), $Utf8); $x = @(foreach ($d in 'Lobby/plugins', 'Grief/plugins', 'Velocity/plugins') { foreach ($j in [IO.Directory]::GetFiles((Join-Path $Root $d), '*.jar')) { $n = "$d/$([IO.Path]::GetFileName($j))"; if (-not $k.Contains("  $n")) { $n } } }); if ($x.Count) { $x } else { 'нет' } }
    Try-Add 'Резервные копии' { $b = Join-Path $Root 'backups'; if ([IO.Directory]::Exists($b)) { $x = @([IO.Directory]::GetFileSystemEntries($b) | ForEach-Object { [IO.Path]::GetFileName($_) }); if ($x.Count) { $x } else { 'нет' } } else { 'нет' } }
}

try {
    Say 'AquaGrief: сбор логов' 'Cyan'; Say "Сервер: $Root"
    if (-not [IO.Directory]::Exists((Join-Path $Root 'Grief'))) { throw 'Рядом нет папок сервера. Файл должен лежать в папке AquaGrief-Server.' }
    Add-Type -AssemblyName System.IO.Compression; Add-Type -AssemblyName System.IO.Compression.FileSystem
    $list = New-Object 'Collections.Generic.List[object]'
    function Take([string]$Folder, [string[]]$Files) { foreach ($f in $Files) { if ($f) { $list.Add(@("$Folder/$([IO.Path]::GetFileName($f) -replace '\.gz$', '')", $f)) } } }
    Take 'launcher' (Newest 'logs' @('launcher*.log', '*-console*.log', '*-errors.log', 'update.log') 20)
    foreach ($s in 'Velocity', 'Lobby', 'Grief') {
        Take "$s/logs" (Newest "$s/logs" @('latest.log', '*.log.gz') 4); Take "$s/crash-reports" (Newest "$s/crash-reports" @('*.txt') 5); Take $s (Newest $s @('hs_err_pid*.log') 3)
    }
    Take 'update' (Newest 'Grief/plugins/AquaGriefRewards' @('rollback-report.txt', 'rollback.pending') 2)
    $b = Join-Path $Root 'backups'; if ([IO.Directory]::Exists($b)) { foreach ($d in [IO.Directory]::GetDirectories($b)) { foreach ($n in 'rollback.json', 'rollback-done.json') { $f = Join-Path $d $n; if ([IO.File]::Exists($f)) { $list.Add(@("update/backups/$([IO.Path]::GetFileName($d))/$n", $f)) } } } }
    $zip = Join-Path $Root ('AquaGrief-logs_{0:yyyy-MM-dd_HH-mm-ss}.zip' -f (Get-Date)); $tmp = "$zip.tmp"; $bad = @(); $ok = 0
    $fs = New-Object IO.FileStream $tmp, 'Create'; $z = New-Object IO.Compression.ZipArchive $fs, ([IO.Compression.ZipArchiveMode]::Create), $false, $Utf8
    try {
        function Put([string]$Name, [string]$Text) { $w = New-Object IO.StreamWriter $z.CreateEntry($Name).Open(), $Utf8; try { $w.Write($Text) } finally { $w.Dispose() } }
        foreach ($x in $list) { try { Put $x[0] (Hide (Read-Tail $x[1])); $ok++ } catch { $bad += "$($x[0]): $($_.Exception.Message)" } }
        Get-Summary; if ($bad.Count) { $sum.Add('Не прочитаны:'); $bad | ForEach-Object { $sum.Add("  $_") } }
        Put 'SUMMARY.txt' (Hide (($sum -join "`r`n") + "`r`n") 2)
    } finally { $z.Dispose(); $fs.Dispose() }
    [IO.File]::Move($tmp, $zip)
    Say "Готово, файлов: $ok" 'Green'; Say "Отправьте разработчику: $zip" 'White'
    Say 'Пароли, токены, ключи, IP-адреса и переписка скрыты. Ники игроков остались: без них ошибку не найти.'
    if ($OnWin -and -not $NoOpen) { try { Start-Process explorer.exe "/select,`"$zip`"" } catch { } }
    exit 0
} catch { Say "[ОШИБКА] $($_.Exception.Message)" 'Red'; exit 1 }
