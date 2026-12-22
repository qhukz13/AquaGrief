# AquaGrief launcher: общие функции. Совместимо с Windows PowerShell 5.1 и PowerShell 7.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }

$script:OnWindows = ($env:OS -eq 'Windows_NT')
$script:Root      = Split-Path -Parent $PSScriptRoot
$script:StateDir  = Join-Path $Root 'runtime/state'
$script:ReqDir    = Join-Path $StateDir 'requests'
$script:LogDir    = Join-Path $Root 'logs'
$script:StateFile = Join-Path $StateDir 'state.json'
$script:LockFile  = Join-Path $StateDir 'supervisor.lock'
$script:JavaName  = if ($OnWindows) { 'java.exe' } else { 'java' }
$script:Utf8      = New-Object Text.UTF8Encoding $false
$script:PackPort  = 25568

# Порядок = порядок запуска. Порты заданы в конфигах серверов, здесь только для проверок.
$script:Components = @(
    @{ Id = 'pack';     Title = 'Ресурс-пак'; Dir = 'Velocity'; Port = 25568; Java = 21; Timeout = 60 }
    @{ Id = 'lobby';    Title = 'Lobby';      Dir = 'Lobby';    Port = 25566; Java = 25; Timeout = 600 }
    @{ Id = 'grief';    Title = 'Grief';      Dir = 'Grief';    Port = 25567; Java = 25; Timeout = 1200 }
    @{ Id = 'velocity'; Title = 'Velocity';   Dir = 'Velocity'; Port = 25565; Java = 21; Timeout = 300 }
)

function Say([string]$Text, [string]$Color = 'Gray') { Write-Host $Text -ForegroundColor $Color }
function Say-Ok([string]$t)   { Say "  [ OK ] $t" 'Green' }
function Say-Warn([string]$t) { Say "  [ !! ] $t" 'Yellow' }
function Say-Err([string]$t)  { Say "  [ОШИБКА] $t" 'Red' }

function Write-TextFile([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, $Utf8) }
function Read-TextFile([string]$Path) { [IO.File]::ReadAllText($Path, $Utf8) }
function New-Dir([string]$Path) { [void][IO.Directory]::CreateDirectory($Path) }

# ---------- настройки ----------
function Get-Settings {
    $s = @{ GRIEF_RAM_MB = 'auto'; LOBBY_RAM_MB = 'auto'; VELOCITY_RAM_MB = 'auto'; JAVA_PATH = ''
            GRIEF_JAVA_PATH = ''; LOBBY_JAVA_PATH = ''; VELOCITY_JAVA_PATH = ''; START_TIMEOUT_SEC = 'auto'; STOP_TIMEOUT_SEC = '180'; PUBLIC_ACCESS = 'no'; PUBLIC_ADDRESS = 'auto' }
    $file = Join-Path $Root 'server-settings.conf'
    if ([IO.File]::Exists($file)) {
        foreach ($line in (Read-TextFile $file) -split "`r?`n") {
            if ($line -match '^\s*([A-Z_]+)\s*=\s*(.*?)\s*$' -and $s.ContainsKey($Matches[1])) { $s[$Matches[1]] = $Matches[2].Trim('"') }
        }
    }
    $s
}

# ---------- сеть ----------
function Test-Public($Settings) { "$($Settings.PUBLIC_ACCESS)".ToLower() -in 'yes', 'y', 'true', '1', 'да' }
function Get-LocalAddresses {
    # IPv4 этого компьютера; первым идёт адрес сети, через которую работает интернет
    $l = @()
    foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ("$($n.OperationalStatus)" -ne 'Up' -or "$($n.NetworkInterfaceType)" -eq 'Loopback') { continue }
        $p = $n.GetIPProperties(); $gw = @($p.GatewayAddresses | Where-Object { "$($_.Address.AddressFamily)" -eq 'InterNetwork' -and "$($_.Address)" -ne '0.0.0.0' }).Count -gt 0
        foreach ($a in $p.UnicastAddresses) { if ("$($a.Address.AddressFamily)" -eq 'InterNetwork' -and "$($a.Address)" -notlike '169.254.*') { $l += New-Object PSObject -Property @{ Ip = "$($a.Address)"; Name = $n.Name; Main = $gw } } }
    }
    @($l | Where-Object { $_.Main }) + @($l | Where-Object { -not $_.Main })
}
function Get-PublicAddress($Settings) {
    $a = "$($Settings.PUBLIC_ADDRESS)".Trim()
    if ($a -and $a -ne 'auto') { if ($a -notmatch '^[A-Za-z0-9.-]+$') { throw "PUBLIC_ADDRESS: '$a' не похоже на адрес. Нужен IP или домен без порта и http://" }; return $a }
    $l = @(Get-LocalAddresses); if ($l.Count) { $l[0].Ip } else { '127.0.0.1' }
}
function Set-Network($Settings) {
    # Lobby и Grief всегда остаются на 127.0.0.1
    $pub = Test-Public $Settings; $ip = if ($pub) { Get-PublicAddress $Settings } else { '127.0.0.1' }
    $edits = @(
        @('Velocity/velocity.toml', '(?m)^bind = "[^"]*"', ('bind = "' + $(if ($pub) { '0.0.0.0' } else { '127.0.0.1' }) + ':25565"')),
        @('Velocity/plugins/forcepack/config.toml', '(?m)^resourcepack\.urls = \["http://[^/"]+/', ('resourcepack.urls = ["http://' + $ip + ':25568/')),
        @('Grief/plugins/voicechat/voicechat-server.properties', '(?m)^bind_address=[^\r\n]*', ('bind_address=' + $(if ($pub) { '*' } else { '127.0.0.1' }))))
    foreach ($e in $edits) {
        $p = Join-Path $Root $e[0]; if (-not [IO.File]::Exists($p)) { continue }
        $t = Read-TextFile $p; if ($t -notmatch $e[1]) { throw "Не найдена сетевая настройка в $($e[0])" }
        $n = [regex]::Replace($t, $e[1], $e[2]); if ($n -cne $t) { Write-TextFile $p $n }
    }
}

# ---------- память ----------
function Get-MemoryMb {
    if ($OnWindows) {
        $o = Get-CimInstance Win32_OperatingSystem
        return @{ Total = [int]($o.TotalVisibleMemorySize / 1024); Free = [int]($o.FreePhysicalMemory / 1024) }
    }
    $t = [IO.File]::ReadAllText('/proc/meminfo')
    @{ Total = [int]([regex]::Match($t, 'MemTotal:\s+(\d+)').Groups[1].Value / 1024); Free = [int]([regex]::Match($t, 'MemAvailable:\s+(\d+)').Groups[1].Value / 1024) }
}
function Get-RamPlan($Settings, $Memory) {
    $t = $Memory.Total
    if     ($t -lt 7000)  { $auto = @{ grief = 2048; lobby = 768;  velocity = 384 } }
    elseif ($t -lt 11000) { $auto = @{ grief = 2560; lobby = 1024; velocity = 512 } }
    elseif ($t -lt 20000) { $auto = @{ grief = 4096; lobby = 1024; velocity = 512 } }
    else                  { $auto = @{ grief = 6144; lobby = 1536; velocity = 768 } }
    $p = @{ Warnings = @() }
    foreach ($id in 'grief', 'lobby', 'velocity') {
        $v = $Settings[$id.ToUpper() + '_RAM_MB']; $n = 0
        if ($v -eq 'auto' -or $v -eq '') { $p[$id] = $auto[$id] }
        elseif ([int]::TryParse($v, [ref]$n) -and $n -ge 256 -and $n -le 65536) { $p[$id] = $n }
        else { $p[$id] = $auto[$id]; $p.Warnings += "server-settings.conf: значение '$v' для $id не подходит (нужно число от 256 до 65536 или auto). Использую $($auto[$id]) МБ." }
    }
    # JVM тратит память и сверх -Xmx: примерно 25% + 200 МБ на процесс
    $p.Sum = $p.grief + $p.lobby + $p.velocity
    $p.Real = [int]($p.Sum * 1.25) + 600
    if ($p.grief -lt 2048) { $p.Warnings += "Grief получает всего $($p.grief) МБ: возможны вылеты, нужно не меньше 2048 МБ." }
    if ($p.Real + 4500 -gt $t) { $p.Warnings += "Серверам нужно около $($p.Real) МБ, а всего в компьютере $t МБ. Windows и клиенту Minecraft нужно ещё 4-5 ГБ: возможны тормоза." }
    if ($p.Real -gt $Memory.Free) { $p.Warnings += "Сейчас свободно только $($Memory.Free) МБ. Закройте браузер и лишние программы." }
    $p
}

# ---------- Java ----------
function Invoke-Capture([string]$File, [string]$Arguments, [int]$TimeoutMs = 20000) {
    $i = New-Object Diagnostics.ProcessStartInfo $File, $Arguments
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($i)
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutMs)) { try { $p.Kill() } catch { }; return '' }
    $p.WaitForExit(); $o.Result + "`n" + $e.Result
}
function Get-JavaInfo([string]$Exe) {
    if (-not $Exe -or -not [IO.File]::Exists($Exe)) { return $null }
    try { $t = Invoke-Capture $Exe '-XshowSettings:properties -version' } catch { return $null }
    $v = [regex]::Match($t, 'java\.specification\.version = (?:1\.)?(\d+)'); if (-not $v.Success) { return $null }
    @{ Exe = $Exe; Major = [int]$v.Groups[1].Value; Bits = [regex]::Match($t, 'sun\.arch\.data\.model = (\d+)').Groups[1].Value }
}
function Get-JavaCandidates($Settings, [string]$Id) {
    $c = @()
    foreach ($p in $Settings[$Id.ToUpper() + '_JAVA_PATH'], $Settings.JAVA_PATH) {
        if ($p) { $c += $p; $c += (Join-Path $p $JavaName); $c += (Join-Path $p "bin/$JavaName") }
    }
    $rt = Join-Path $Root 'runtime'
    if ([IO.Directory]::Exists($rt)) {
        foreach ($d in [IO.Directory]::GetDirectories($rt)) { $c += (Join-Path $d "bin/$JavaName") }
    }
    if ($env:JAVA_HOME) { $c += (Join-Path $env:JAVA_HOME "bin/$JavaName") }
    $cmd = Get-Command $JavaName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $c += $cmd.Path }
    if ($OnWindows) {
        foreach ($b in 'Eclipse Adoptium', 'Java', 'Microsoft', 'Zulu', 'BellSoft', 'Amazon Corretto') {
            $d = Join-Path $env:ProgramFiles $b
            if ([IO.Directory]::Exists($d)) { foreach ($x in [IO.Directory]::GetDirectories($d)) { $c += (Join-Path $x "bin/$JavaName") } }
        }
    }
    $c | Where-Object { $_ -and [IO.File]::Exists($_) } | Select-Object -Unique
}
$script:JavaCache = @{}
function Find-Java($Settings, [string]$Id, [int]$Min) {
    # берём первую Java 25 из списка; если её нет, подойдёт первая более новая/достаточная
    $fallback = $null
    foreach ($exe in @(Get-JavaCandidates $Settings $Id)) {
        if (-not $JavaCache.ContainsKey($exe)) { $JavaCache[$exe] = Get-JavaInfo $exe }
        $j = $JavaCache[$exe]
        if (-not $j -or $j.Bits -ne '64' -or $j.Major -lt $Min) { continue }
        if ($j.Major -eq 25) { return $j }
        if (-not $fallback) { $fallback = $j }
    }
    $fallback
}
function Install-Java {
    # Eclipse Temurin JRE 25 с официального API Adoptium, только в папку runtime. Систему не меняет.
    $rt = Join-Path $Root 'runtime'; $tmp = Join-Path $rt 'download'; $dst = Join-Path $rt 'java25'
    New-Dir $tmp
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Say '  Запрашиваю api.adoptium.net...'
        $r = @(Invoke-RestMethod -UseBasicParsing -TimeoutSec 30 -Uri 'https://api.adoptium.net/v3/assets/latest/25/hotspot?architecture=x64&image_type=jre&os=windows&vendor=eclipse')
        $pkg = $r[0].binary.package
        if ($pkg.link -notmatch '^https://github\.com/adoptium/' -or $pkg.checksum -notmatch '^[0-9a-f]{64}$') { throw 'Неожиданный ответ сервера Adoptium.' }
        $zip = Join-Path $tmp 'jre.zip'
        Say "  Скачиваю $($pkg.name) ($([int]($pkg.size / 1MB)) МБ)..."
        Invoke-WebRequest -UseBasicParsing -Uri $pkg.link -OutFile $zip
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower() -ne $pkg.checksum) { throw 'Контрольная сумма SHA-256 не совпала. Файл удалён, попробуйте ещё раз.' }
        Say-Ok 'SHA-256 совпала с официальной'
        $un = Join-Path $tmp 'unpacked'
        if ([IO.Directory]::Exists($un)) { [IO.Directory]::Delete($un, $true) }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $un)
        $inner = [IO.Directory]::GetDirectories($un)[0]
        if (-not (Get-JavaInfo (Join-Path $inner "bin/$JavaName"))) { throw 'Скачанная Java не запускается. Проверьте антивирус.' }
        if ([IO.Directory]::Exists($dst)) { [IO.Directory]::Delete($dst, $true) }
        [IO.Directory]::Move($inner, $dst)
        Say-Ok 'Java 25 распакована в runtime\java25'
    } finally { if ([IO.Directory]::Exists($tmp)) { try { [IO.Directory]::Delete($tmp, $true) } catch { } } }
}

# ---------- секреты, EULA ----------
function New-Secret([int]$Length) {
    $abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'; $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $b = New-Object byte[] 1; $o = New-Object Text.StringBuilder
    while ($o.Length -lt $Length) { $rng.GetBytes($b); if ($b[0] -lt 248) { [void]$o.Append($abc[$b[0] % 62]) } }
    $rng.Dispose(); $o.ToString()
}
function Sync-Secrets {
    # единственный источник: Velocity/forwarding.secret. Backend'ы получают его копию.
    $changed = $false; $f = Join-Path $Root 'Velocity/forwarding.secret'
    $secret = if ([IO.File]::Exists($f)) { (Read-TextFile $f).Trim() } else { '' }
    if ($secret -notmatch '^[A-Za-z0-9]{32,}$') { $secret = New-Secret 64; Write-TextFile $f $secret; $changed = $true }
    $rx = [regex]'(?m)^(  velocity:[^\n]*\n(?:    [^\n]*\n)*?    secret:)[^\n\r]*'
    foreach ($b in 'Lobby', 'Grief') {
        $p = Join-Path $Root "$b/config/paper-global.yml"; $t = Read-TextFile $p
        if (-not $rx.IsMatch($t)) { throw "В $b\config\paper-global.yml не найден раздел proxies.velocity.secret" }
        $n = $rx.Replace($t, '$1 ' + $secret, 1)
        if ($n -cne $t) { Write-TextFile $p $n; $changed = $true }
    }
    $p = Join-Path $Root 'Velocity/plugins/limboauth/config.yml'; $t = Read-TextFile $p
    if ($t.Contains('GENERATED_ON_FIRST_RUN')) { Write-TextFile $p $t.Replace('GENERATED_ON_FIRST_RUN', (New-Secret 24)); $changed = $true }
    $changed
}
function Test-Eula {
    foreach ($b in 'Lobby', 'Grief') {
        $p = Join-Path $Root "$b/eula.txt"
        if (-not [IO.File]::Exists($p) -or (Read-TextFile $p) -notmatch '(?m)^\s*eula\s*=\s*true\s*$') { return $false }
    }
    $true
}
function Request-Eula {
    Say ''
    Say 'Сервер Minecraft можно запускать только после согласия с лицензией Mojang (EULA):' 'White'
    Say '    https://aka.ms/MinecraftEULA' 'Cyan'
    $a = Read-Host 'Вы прочитали EULA и принимаете её? Напишите yes или да'
    if ("$a".Trim().ToLower() -notin 'yes', 'да') { Say-Warn 'EULA не принята. Без этого серверы не запустятся.'; return $false }
    foreach ($b in 'Lobby', 'Grief') { Write-TextFile (Join-Path $Root "$b/eula.txt") "# Accepted by the server owner via AquaGrief setup: https://aka.ms/MinecraftEULA`r`neula=true`r`n" }
    Say-Ok 'EULA принята вами'
    $true
}

# ---------- порты и процессы ----------
function Test-PortBusy([int]$Port) { @([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners() | Where-Object { $_.Port -eq $Port }).Count -gt 0 }
function Get-PortOwner([int]$Port) {
    try { $c = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction Stop | Select-Object -First 1; $p = Get-Process -Id $c.OwningProcess; return "$($p.ProcessName), PID $($p.Id)" } catch { return 'неизвестная программа' }
}
function Test-Tcp([int]$Port) {
    $c = New-Object Net.Sockets.TcpClient
    try { $r = $c.BeginConnect('127.0.0.1', $Port, $null, $null); if (-not $r.AsyncWaitHandle.WaitOne(1500)) { return $false }; $c.EndConnect($r); return $true } catch { return $false } finally { $c.Close() }
}
function Test-Minecraft([int]$Port) {
    # настоящий запрос статуса: открытый порт ещё не значит, что сервер принимает игроков
    $c = New-Object Net.Sockets.TcpClient
    try {
        $r = $c.BeginConnect('127.0.0.1', $Port, $null, $null); if (-not $r.AsyncWaitHandle.WaitOne(1500)) { return $false }; $c.EndConnect($r)
        $s = $c.GetStream(); $s.ReadTimeout = 3000; $s.WriteTimeout = 3000
        # рукопожатие: протокол 774 (1.21.11), адрес 127.0.0.1, следующий этап 1 (статус), затем сам запрос
        $b = [byte[]](@(16, 0, 0x86, 0x06, 9) + [Text.Encoding]::ASCII.GetBytes('127.0.0.1') + @([byte]($Port -shr 8), [byte]($Port -band 255), 1, 1, 0))
        $b[0] = [byte]($b.Length - 3); $s.Write($b, 0, $b.Length); $s.Flush()
        $buf = New-Object byte[] 512; $t = ''
        while ($t.Length -lt 8192 -and $t -notmatch '"(version|players|description)"') { $n = $s.Read($buf, 0, $buf.Length); if ($n -le 0) { return $false }; $t += [Text.Encoding]::ASCII.GetString($buf, 0, $n) }
        return $t -match '"(version|players|description)"'
    } catch { return $false } finally { $c.Close() }
}
function Test-OwnProcess($Rec) {
    # PID в Windows переиспользуются, поэтому сверяем ещё и время старта
    if (-not $Rec -or -not $Rec.pid) { return $false }
    try { $p = [Diagnostics.Process]::GetProcessById([int]$Rec.pid); return (-not $p.HasExited -and [Math]::Abs($p.StartTime.ToUniversalTime().Ticks - [long]$Rec.ticks) -lt 20000000) } catch { return $false }
}

# ---------- ресурс-пак ----------
function Read-ZipText($Zip, [string]$Name) {
    $e = $Zip.GetEntry($Name); if (-not $e) { return $null }
    $r = New-Object IO.StreamReader $e.Open(), $Utf8; try { $r.ReadToEnd() } finally { $r.Dispose() }
}
function Update-ResourcePack([int]$WaitSec = 30) {
    # BetterModel собирает модели мобов при старте Grief. Добавляем их в копию основного пака и обновляем хеш в ForcePack.
    # Возвращает текст предупреждения или пустую строку.
    Add-Type -AssemblyName System.IO.Compression; Add-Type -AssemblyName System.IO.Compression.FileSystem
    $base = Join-Path $Root 'Velocity/resourcepack-base/AquaGrief-Base.zip'; $out = Join-Path $Root 'Velocity/resourcepack/AquaGrief-ResourcePack.zip'
    $gen = Join-Path $Root 'Grief/plugins/BetterModel/build.zip'; $stamp = Join-Path $StateDir 'pack.key'; $warn = ''
    try {
        if ([IO.File]::Exists((Join-Path $Root 'Grief/plugins/BetterModel.jar'))) {
            $sw = [Diagnostics.Stopwatch]::StartNew(); $ok = $false
            while (-not $ok) {
                if ([IO.File]::Exists($gen)) { try { $z = [IO.Compression.ZipFile]::OpenRead($gen); $ok = $z.Entries.Count -gt 0; $z.Dispose() } catch { } }
                if (-not $ok) { if ($sw.Elapsed.TotalSeconds -gt $WaitSec) { throw 'BetterModel не создал файл с моделями' }; Start-Sleep -Milliseconds 500 }
            }
            $key = (Get-FileHash -LiteralPath $base -Algorithm SHA256).Hash + (Get-FileHash -LiteralPath $gen -Algorithm SHA256).Hash
            if (-not [IO.File]::Exists($out) -or -not [IO.File]::Exists($stamp) -or (Read-TextFile $stamp) -ne $key) {
                $tmp = "$out.tmp"; [IO.File]::Copy($base, $tmp, $true)
                $src = [IO.Compression.ZipFile]::OpenRead($gen)
                try {
                    $dst = [IO.Compression.ZipFile]::Open($tmp, [IO.Compression.ZipArchiveMode]::Update)
                    try {
                        foreach ($e in $src.Entries) {
                            if (-not $e.Name -or $e.FullName -in 'pack.mcmeta', 'pack.png' -or $dst.GetEntry($e.FullName)) { continue }
                            $o = $dst.CreateEntry($e.FullName).Open(); $i = $e.Open(); try { $i.CopyTo($o) } finally { $i.Dispose(); $o.Dispose() }
                        }
                        $add = (Read-ZipText $src 'pack.mcmeta' | ConvertFrom-Json).overlays
                        if ($add -and @($add.entries).Count) {
                            $meta = Read-ZipText $dst 'pack.mcmeta' | ConvertFrom-Json
                            $meta.overlays.entries = @($meta.overlays.entries) + @($add.entries)
                            $dst.GetEntry('pack.mcmeta').Delete()
                            $o = $dst.CreateEntry('pack.mcmeta').Open(); $b = $Utf8.GetBytes(($meta | ConvertTo-Json -Depth 20)); try { $o.Write($b, 0, $b.Length) } finally { $o.Dispose() }
                        }
                    } finally { $dst.Dispose() }
                } finally { $src.Dispose() }
                Move-Item -LiteralPath $tmp -Destination $out -Force; Write-TextFile $stamp $key
            }
        }
    } catch { $warn = "Модели мобов не попали в ресурс-пак: $($_.Exception.Message). Вместо них будут видны обычные предметы или пустота, см. docs\TROUBLESHOOTING.md" }
    $sha = (Get-FileHash -LiteralPath $out -Algorithm SHA1).Hash.ToLower()
    $cfg = Join-Path $Root 'Velocity/plugins/forcepack/config.toml'; $t = Read-TextFile $cfg
    $n = [regex]::Replace($t, '(?m)^(resourcepack\.hashes = \[")[0-9a-fA-F]{40}("\])', ('${1}' + $sha + '${2}'))
    if ($n -cne $t) { Write-TextFile $cfg $n }
    $warn
}

# ---------- обмен с супервизором ----------
function Write-Atomic([string]$Path, [string]$Text) {
    $tmp = "$Path.$PID.tmp"; Write-TextFile $tmp $Text
    for ($i = 0; ; $i++) { try { Move-Item -LiteralPath $tmp -Destination $Path -Force; return } catch { if ($i -ge 20) { throw }; Start-Sleep -Milliseconds 50 } }
}
function Read-State {
    for ($i = 0; $i -lt 10; $i++) {
        if (-not [IO.File]::Exists($StateFile)) { return $null }
        try { return (Read-TextFile $StateFile | ConvertFrom-Json) } catch { Start-Sleep -Milliseconds 60 }
    }
    $null
}
function Test-Supervisor {
    # супервизор держит файл открытым монопольно, пока жив
    if (-not [IO.File]::Exists($LockFile)) { return $false }
    try { $f = [IO.File]::Open($LockFile, 'Open', 'ReadWrite', 'None'); $f.Close(); return $false } catch { return $true }
}
function Send-Request($Data) {
    New-Dir $ReqDir
    Write-Atomic (Join-Path $ReqDir ('{0:D20}-{1}.json' -f [DateTime]::UtcNow.Ticks, [Guid]::NewGuid().ToString('N'))) ($Data | ConvertTo-Json -Compress)
}
function Get-Orphans {
    # процессы AquaGrief, оставшиеся без супервизора
    $s = Read-State; if (-not $s -or (Test-Supervisor)) { return @() }
    @($s.components.PSObject.Properties | Where-Object { Test-OwnProcess $_.Value } | ForEach-Object { @{ Id = $_.Name; Pid = [int]$_.Value.pid } })
}
function Show-LogTail([string]$Id, [int]$Lines = 25) {
    $f = Join-Path $LogDir "$Id-console.log"
    if (-not [IO.File]::Exists($f)) { return }
    $s = New-Object IO.FileStream $f, 'Open', 'Read', 'ReadWrite,Delete'
    try { if ($s.Length -gt 60000) { [void]$s.Seek(-60000, 'End') }; $t = (New-Object IO.StreamReader $s, $Utf8).ReadToEnd() } finally { $s.Dispose() }
    Say "  --- последние строки logs\$Id-console.log ---" 'DarkGray'
    ($t.TrimEnd() -split "`r?`n" | Select-Object -Last $Lines) | ForEach-Object { Say "  $_" 'DarkGray' }
}

# ---------- проверки перед запуском ----------
function Invoke-Checks([switch]$Full) {
    $ok = $true; $settings = Get-Settings
    Say ''; Say 'Проверка сборки' 'White'
    foreach ($f in 'Velocity/velocity.jar', 'Velocity/velocity.toml', 'Lobby/server.jar', 'Lobby/server.properties', 'Grief/server.jar', 'Grief/server.properties',
                   'Lobby/config/paper-global.yml', 'Grief/config/paper-global.yml', 'Velocity/plugins/limboauth/config.yml', 'Velocity/resourcepack/AquaGrief-ResourcePack.zip', 'Velocity/resourcepack-base/AquaGrief-Base.zip', 'server-settings.conf') {
        if (-not [IO.File]::Exists((Join-Path $Root $f))) { Say-Err "Нет файла $f. Распакуйте архив заново целиком."; $ok = $false }
    }
    if (-not $ok) { return $false }
    Say-Ok 'Структура папок и основные файлы'
    if ($Full) {
        $bad = @()
        foreach ($l in (Read-TextFile (Join-Path $PSScriptRoot 'files.sha256')) -split "`n") {
            if ($l -notmatch '^([0-9a-f]{64})  (.+?)\s*$') { continue }
            $h = $Matches[1]; $n = $Matches[2]; $p = Join-Path $Root $n
            if (-not [IO.File]::Exists($p)) { $bad += "нет файла: $n" } elseif ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() -ne $h) { $bad += "изменён: $n" }
        }
        if ($bad.Count) { $bad | ForEach-Object { Say-Warn $_ }; Say-Warn 'Если вы сами обновляли плагины, это нормально. Иначе распакуйте архив заново.' } else { Say-Ok 'Контрольные суммы JAR-файлов совпадают' }
    }
    if ($OnWindows) {
        $acp = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
        if ($PSVersionTable.PSVersion.Major -le 5) { $acp = [Text.Encoding]::Default }
        if ($acp.GetString($acp.GetBytes($Root)) -cne $Root) { Say-Err "Java не сможет открыть путь '$Root': в нём есть символы, которых нет в кодировке Windows. Перенесите папку, например, в C:\AquaGrief-Server"; $ok = $false }
        if ($Root.Length -gt 100) { Say-Warn 'Очень длинный путь к папке. Если будут ошибки файлов, перенесите её ближе к корню диска.' }
        if ($Root -match 'OneDrive') { Say-Warn 'Папка лежит в OneDrive: синхронизация может повредить миры. Лучше перенести её, например, в C:\AquaGrief-Server' }
    }
    if ($Root -match '[!"%]') { Say-Warn 'В пути есть символы ! или %. Если START.bat не работает, переименуйте папку.' }

    $need = @($Components | Where-Object { -not (Find-Java $settings $_.Id $_.Java) })
    if ($need.Count) {
        Say-Warn ('Не найдена 64-битная Java ' + (($need | ForEach-Object { $_.Java } | Measure-Object -Maximum).Maximum) + ' или новее.')
        Say '  Могу скачать официальную переносную Java 25 (Eclipse Temurin, около 60 МБ) в папку runtime.'
        Say '  Установщик и права администратора не нужны, система не изменится.'
        if ("$(Read-Host '  Скачать? (y/n)')".Trim().ToLower() -in 'y', 'yes', 'д', 'да') {
            try { Install-Java; $JavaCache.Clear() } catch { Say-Err "Не удалось скачать Java: $($_.Exception.Message)" }
        }
        $need = @($Components | Where-Object { -not (Find-Java $settings $_.Id $_.Java) })
    }
    if ($need.Count) { Say-Err 'Без Java 25 серверы не запустятся. Вручную: https://adoptium.net/temurin/releases/?version=25'; $ok = $false }
    else { $j = Find-Java $settings 'grief' 25; Say-Ok "Java $($j.Major): $($j.Exe)" }

    foreach ($c in $Components) {
        if (Test-PortBusy $c.Port) { Say-Err "Порт $($c.Port) ($($c.Title)) занят: $(Get-PortOwner $c.Port). Закройте эту программу."; $ok = $false }
    }
    if ($ok) { Say-Ok 'Порты 25565-25568 свободны' }

    $first = -not [IO.Directory]::Exists((Join-Path $Root 'Grief/versions'))
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Root))).AvailableFreeSpace / 1GB
    if ($free -lt 1) { Say-Err ('Мало места на диске: {0:N1} ГБ. Нужно хотя бы 3 ГБ.' -f $free); $ok = $false }
    elseif ($free -lt 5) { Say-Warn ('На диске всего {0:N1} ГБ: миры растут, освободите место.' -f $free) } else { Say-Ok ('Свободно на диске: {0:N0} ГБ' -f $free) }

    $mem = Get-MemoryMb; $plan = Get-RamPlan $settings $mem
    Say-Ok "Память: всего $($mem.Total) МБ, свободно $($mem.Free) МБ. Выделяем: Grief $($plan.grief), Lobby $($plan.lobby), Velocity $($plan.velocity) МБ"
    $plan.Warnings | ForEach-Object { Say-Warn $_ }

    if ($first) {
        try { $q = [Net.WebRequest]::Create('https://piston-data.mojang.com/'); $q.Method = 'HEAD'; $q.Timeout = 8000; $q.GetResponse().Close(); Say-Ok 'Интернет есть (первый запуск докачает файлы Mojang и библиотеки)' }
        catch [Net.WebException] { if ($_.Exception.Response) { Say-Ok 'Интернет есть (первый запуск докачает файлы Mojang и библиотеки)' } else { Say-Warn 'Нет связи с серверами Mojang. Первый запуск требует интернета, дальше можно без него.' } }
        catch { Say-Warn 'Не удалось проверить интернет. Он нужен для первого запуска.' }
    }
    try {
        Set-Network $settings
        if (Test-Public $settings) { Say-Ok "Вход с других компьютеров включён, ресурс-пак по адресу $(Get-PublicAddress $settings). Выключить: PUBLIC_ACCESS=no" } else { Say-Ok 'Вход только с этого компьютера (PUBLIC_ACCESS=no)' }
    } catch { Say-Err $_.Exception.Message; $ok = $false }
    if (Sync-Secrets) { Say-Ok 'Созданы уникальные секретные ключи (их не нужно никому отправлять)' } else { Say-Ok 'Секретные ключи на месте и совпадают' }
    if (Test-Eula) { Say-Ok 'EULA Minecraft принята' } elseif (-not (Request-Eula)) { $ok = $false }
    $ok
}
