. (Join-Path $PSScriptRoot 'lib.ps1')
# Обновление AquaGrief из GitHub. Миры, игроки, ключи и базы данных не изменяются.
$RepoUrl = if ($env:AQUAGRIEF_REPO) { $env:AQUAGRIEF_REPO } else { 'https://github.com/qhukz13/AquaGrief.git' }
$Branch = 'main'
$GitDir = Join-Path $Root 'runtime/repo.git'; $Tmp = Join-Path $Root 'runtime/update-tmp'; $Stamp = Join-Path $Root 'runtime/update.commit'
# никогда не трогаем: данные этого сервера
$Protected = '^(Grief|Lobby)/world[^/]*/|^(logs|runtime|backups)/|^Velocity/(resourcepack/|forwarding\.secret$)|(^|/)(eula\.txt|ops\.json|whitelist\.json|banned-[a-z]+\.json|usercache\.json)$|\.db$|^\.git'
# код самой сборки: всегда берём новую версию
$Code = '^(scripts|docs)/|^[A-Z]+\.bat$|^README\.txt$'
$Text = '\.(yml|yaml|json|conf|toml|properties|txt|md|bbmodel|mcmeta)$'

function Find-Git {
    $c = @((Join-Path $Root 'runtime/git/cmd/git.exe'))
    $g = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($g) { $c = @($g.Path) + $c }
    if ($OnWindows) { $c += (Join-Path $env:ProgramFiles 'Git/cmd/git.exe') }
    foreach ($x in $c) {
        if (-not [IO.File]::Exists($x)) { continue }
        try { $m = [regex]::Match((Invoke-Capture $x '--version'), 'version (\d+)\.(\d+)'); if ($m.Success -and ([int]$m.Groups[1].Value * 1000 + [int]$m.Groups[2].Value) -ge 2030) { return $x } } catch { }
    }
    $null
}
function Install-Git {
    # переносной MinGit из официального репозитория Git for Windows, только в папку runtime
    $dl = Join-Path $Root 'runtime/git-download'; New-Dir $dl
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod -UseBasicParsing -TimeoutSec 30 -Headers @{ 'User-Agent' = 'server-updater' } -Uri 'https://api.github.com/repos/git-for-windows/git/releases/latest'
        $a = @($r.assets | Where-Object { $_.name -match '^MinGit-[\d.]+-64-bit\.zip$' })[0]
        if (-not $a -or $a.browser_download_url -notmatch '^https://github\.com/git-for-windows/git/' -or $a.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw 'неожиданный ответ GitHub' }
        Say "  Скачиваю $($a.name) ($([int]($a.size / 1MB)) МБ)..."
        $zip = Join-Path $dl 'git.zip'; Invoke-WebRequest -UseBasicParsing -Uri $a.browser_download_url -OutFile $zip
        if ('sha256:' + (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower() -ne $a.digest) { throw 'контрольная сумма не совпала' }
        Say-Ok 'SHA-256 совпала с официальной'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $un = Join-Path $dl 'x'; [IO.Compression.ZipFile]::ExtractToDirectory($zip, $un)
        $dst = Join-Path $Root 'runtime/git'; if ([IO.Directory]::Exists($dst)) { [IO.Directory]::Delete($dst, $true) }
        [IO.Directory]::Move($un, $dst); Say-Ok 'Git распакован в runtime\git'
    } finally { try { [IO.Directory]::Delete($dl, $true) } catch { } }
}
function Invoke-Git([string]$Arguments, [string]$InputText, [switch]$Quiet, [switch]$AnyCode) {
    $i = New-Object Diagnostics.ProcessStartInfo $Git, ('-c core.quotepath=false -c core.autocrlf=false -c core.longpaths=true -c gc.auto=0 ' + $Arguments)
    $i.UseShellExecute = $false; $i.WorkingDirectory = $Root; $i.RedirectStandardOutput = $true; $i.RedirectStandardInput = $true
    $i.StandardOutputEncoding = $Utf8; $i.EnvironmentVariables['GIT_LITERAL_PATHSPECS'] = '1'
    foreach ($v in 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE') { if ($i.EnvironmentVariables.ContainsKey($v)) { $i.EnvironmentVariables.Remove($v) } }
    try { [Console]::InputEncoding = $Utf8 } catch { }
    $p = [Diagnostics.Process]::Start($i); $o = $p.StandardOutput.ReadToEndAsync()
    if ($InputText) { $b = $Utf8.GetBytes($InputText); $p.StandardInput.BaseStream.Write($b, 0, $b.Length) }
    $p.StandardInput.BaseStream.Dispose(); $p.WaitForExit(); $script:GitCode = $p.ExitCode
    if ($p.ExitCode -ne 0 -and -not $AnyCode) { throw "git $(($Arguments -split ' ')[0..2] -join ' '): код $($p.ExitCode)" }
    $o.Result
}
$gitArg = "--git-dir=`"$GitDir`""
function Get-Tree([string]$Commit) {
    $h = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    foreach ($l in (Invoke-Git "$gitArg ls-tree -r -z $Commit").Split([char]0)) { if ($l -match '^\d+ blob ([0-9a-f]+)\t([\s\S]+)$') { $h[$Matches[2]] = $Matches[1] } }
    , $h
}
function Pick($Dict, [string]$Key) { $v = $null; if ($Dict.TryGetValue($Key, [ref]$v)) { $v } else { $null } }
function Export-Files([string]$Commit, [string[]]$Paths, [string]$Dir) {
    # git сам докачивает только нужные файлы
    if (-not $Paths.Count) { return }
    New-Dir $Dir; $lst = Join-Path $Tmp 'list'; Write-TextFile $lst (($Paths -join "`0") + "`0")
    [void](Invoke-Git "$gitArg --work-tree=`"$Dir`" checkout $Commit --pathspec-from-file=`"$lst`" --pathspec-file-nul")
}

Say 'AquaGrief: обновление' 'Cyan'
if ((Test-Supervisor) -or @(Get-Orphans).Count) { Say-Err 'Сервер работает. Сначала запустите STOP.bat.'; exit 1 }
try {
    $Git = Find-Git
    if (-not $Git) { Say 'Git не найден, скачиваю переносную версию (права администратора не нужны).'; Install-Git; $Git = Find-Git; if (-not $Git) { throw 'Git не запускается. Проверьте антивирус.' } }
    if ([IO.Directory]::Exists($Tmp)) { [IO.Directory]::Delete($Tmp, $true) }; New-Dir $Tmp
    if (-not [IO.File]::Exists((Join-Path $GitDir 'HEAD'))) { [void](Invoke-Git "init -q --bare `"$GitDir`"") }
    foreach ($kv in @('remote.origin.url', $RepoUrl), @('remote.origin.promisor', 'true'), @('remote.origin.partialclonefilter', 'blob:none')) { [void](Invoke-Git "$gitArg config $($kv[0]) `"$($kv[1])`"") }
    Say 'Проверяю обновления...'
    try { [void](Invoke-Git "$gitArg fetch -q --no-tags --filter=blob:none origin +refs/heads/${Branch}:refs/remotes/origin/$Branch") }
    catch { throw 'Не удалось получить обновления. Проверьте интернет. Если репозиторий закрытый, нужен вход в аккаунт GitHub, у которого есть к нему доступ.' }
    $new = (Invoke-Git "$gitArg rev-parse refs/remotes/origin/$Branch").Trim()
    if ([IO.File]::Exists($Stamp) -and (Read-TextFile $Stamp).Trim() -eq $new) { Say-Ok 'У вас последняя версия.'; exit 0 }

    $treeNew = Get-Tree $new; $commits = @((Invoke-Git "$gitArg rev-list --first-parent --max-count=200 $new").Split("`n") | Where-Object { $_ })
    $trees = @{}; foreach ($c in $commits) { $trees[$c] = Get-Tree $c }
    # какие версии каждого файла когда-либо выпускались: такой файл пользователь не менял
    $known = New-Object 'Collections.Generic.HashSet[string]'; $all = New-Object 'Collections.Generic.HashSet[string]'
    foreach ($c in $commits) { foreach ($p in $trees[$c].Keys) { if ($p -notmatch $Protected) { [void]$all.Add($p); [void]$known.Add("$($trees[$c][$p]) $p") } } }
    $have = @($all | Where-Object { [IO.File]::Exists((Join-Path $Root $_)) }); $local = New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    if ($have.Count) { $hs = (Invoke-Git "$gitArg --work-tree=`"$Root`" hash-object --no-filters --stdin-paths" (($have -join "`n") + "`n")).Split("`n"); for ($k = 0; $k -lt $have.Count; $k++) { $local[$have[$k]] = $hs[$k].Trim() } }
    # установленная версия: записанная при прошлом обновлении либо самая похожая (без скриптов: их могли скопировать отдельно; при равенстве старшая)
    $base = if ([IO.File]::Exists($Stamp)) { (Read-TextFile $Stamp).Trim() } else { '' }
    if (-not $trees.ContainsKey($base)) { $best = -1; foreach ($c in $commits) { $n = 0; foreach ($p in $have) { if ($p -notmatch $Code -and (Pick $trees[$c] $p) -eq $local[$p]) { $n++ } }; if ($n -ge $best) { $best = $n; $base = $c } } }
    $treeBase = $trees[$base]

    $put = @(); $merge = @(); $del = @(); $keep = @()
    foreach ($p in $all) {
        $n = Pick $treeNew $p; $l = Pick $local $p; $b = Pick $treeBase $p
        if ($n -eq $l) { continue }
        if (-not $n) { if ($l -and $known.Contains("$l $p") -and $b) { $del += $p }; continue }
        if (-not $l) { if (-not $b) { $put += $p }; continue }      # удалённое вами не возвращаем
        if ($known.Contains("$l $p") -or $p -match $Code) { $put += $p; continue }
        if ($b -eq $n) { continue }                                 # меняли только вы
        if ($b -and $p -match $Text) { $merge += $p } else { $keep += $p }
    }
    if (-not ($put.Count + $merge.Count + $del.Count + $keep.Count)) { Write-TextFile $Stamp $new; Say-Ok 'У вас последняя версия.'; exit 0 }
    Say "Найдено обновление: новых и изменённых файлов $($put.Count + $merge.Count), удалённых $($del.Count). Скачиваю..."
    $nd = Join-Path $Tmp 'new'; $bd = Join-Path $Tmp 'base'
    Export-Files $new ($put + $merge + $keep) $nd; Export-Files $base $merge $bd

    $bk = Join-Path $Root ('backups/update-{0:yyyy-MM-dd_HH-mm-ss}' -f (Get-Date))
    function Backup([string]$p) { $s = Join-Path $Root $p; if ([IO.File]::Exists($s)) { $d = Join-Path $bk $p; New-Dir (Split-Path -Parent $d); [IO.File]::Copy($s, $d, $true) } }
    function Keep-New([string]$p) { $d = Join-Path $bk "_new/$p"; New-Dir (Split-Path -Parent $d); [IO.File]::Copy((Join-Path $nd $p), $d, $true) }
    $done = 0
    foreach ($p in $merge) {
        $m = Join-Path $Tmp 'merged'; [IO.File]::Copy((Join-Path $Root $p), $m, $true)
        [void](Invoke-Git "$gitArg merge-file -q `"$m`" `"$(Join-Path $bd $p)`" `"$(Join-Path $nd $p)`"" -AnyCode)
        if ($GitCode -eq 0) { Backup $p; [IO.File]::Copy($m, (Join-Path $Root $p), $true); $done++ } else { $keep += $p }
    }
    foreach ($p in $put) { Backup $p; $d = Join-Path $Root $p; New-Dir (Split-Path -Parent $d); [IO.File]::Copy((Join-Path $nd $p), $d, $true); $done++ }
    foreach ($p in $del) { Backup $p; [IO.File]::Delete((Join-Path $Root $p)) }
    foreach ($p in $keep) { Keep-New $p }
    Write-TextFile $Stamp $new
    Say-Ok "Обновлено файлов: $done, удалено: $($del.Count). Миры, игроки и ключи не тронуты."
    if ([IO.Directory]::Exists($bk)) { Say "  Прежние версии: $bk" }
    if ($keep.Count) { Say-Warn 'Эти файлы изменены и у вас, и в обновлении. Оставлены ваши, новые лежат в папке _new рядом с прежними:'; $keep | ForEach-Object { Say "    $_" } }
    Say ''; Say 'Готово. Запустите START.bat' 'Green'; exit 0
} catch { Say ''; Say-Err $_.Exception.Message; Say 'Сервер можно запускать и без обновления.'; exit 1 }
finally { if ([IO.Directory]::Exists($Tmp)) { try { [IO.Directory]::Delete($Tmp, $true) } catch { } } }
