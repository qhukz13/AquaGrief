param([string]$Mode)
. (Join-Path $PSScriptRoot 'lib.ps1')
# Переключает античит Grief между режимом проверки (без банов и киков) и штатным.
$Cfg = Join-Path $Root 'Grief/plugins/GroundedGrim/punishments.yml'
$Files = @{ test = 'docs/anticheat/test.yml'; normal = 'docs/anticheat/normal.yml' }
$Title = @{ test = 'ПРОВЕРКА: пишет в лог, но не банит и не выгоняет'; normal = 'ШТАТНЫЙ: сам банит и выгоняет' }
function Get-Mode { if (-not [IO.File]::Exists($Cfg)) { return $null }; if ((Read-TextFile $Cfg) -match '(?m)^\s*-\s*"?\d+:\d+ (ban|kick)\b') { 'normal' } else { 'test' } }
try {
    Say 'AquaGrief: античит' 'Cyan'
    $now = Get-Mode; if (-not $now) { throw 'Не найден файл Grief\plugins\GroundedGrim\punishments.yml' }
    Say "Сейчас: $($Title[$now])" 'White'
    if (-not $Mode) { Say '  1 - режим проверки (для тестов)'; Say '  2 - штатный режим (перед открытием сервера)'; $Mode = @{ '1' = 'test'; '2' = 'normal' }["$(Read-Host 'Номер, или Enter чтобы ничего не менять')".Trim()] }
    if (-not $Mode) { Say 'Ничего не изменено.'; exit 0 }
    if (-not $Files.ContainsKey($Mode)) { throw 'Режим: test или normal' }
    if ($Mode -eq $now) { Say-Ok 'Этот режим уже включён.'; exit 0 }
    $src = Join-Path $Root $Files[$Mode]; if (-not [IO.File]::Exists($src)) { throw "Нет файла $($Files[$Mode])" }
    $bk = Join-Path $Root ('backups/anticheat-{0:yyyy-MM-dd_HH-mm-ss}.yml' -f (Get-Date)); New-Dir (Split-Path -Parent $bk); [IO.File]::Copy($Cfg, $bk, $true)
    Write-Atomic $Cfg (Read-TextFile $src)
    if ((Get-Mode) -ne $Mode) { throw 'Файл не переключился.' }
    Say-Ok "Включён режим $($Title[$Mode])"; Say "  Прежний файл: $bk"
    $s = Read-State
    if ((Test-Supervisor) -and $s.components.grief.status -eq 'online') { Send-Request @{ action = 'command'; target = 'grief'; text = 'grim reload' }; Say '  Команда grim reload отправлена на Grief. Если режим не сменился, перезапустите сервер.' }
    else { Say '  Режим заработает при следующем запуске.' }
    exit 0
} catch { Say-Err $_.Exception.Message; exit 1 }
