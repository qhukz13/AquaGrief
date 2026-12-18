# Отправляет Ctrl+C одному процессу AquaGrief (его PID передаёт stop.ps1). Запускается отдельным процессом.
param([Parameter(Mandatory = $true)][uint32]$TargetPid)
Add-Type -Namespace AquaGrief -Name Con -MemberDefinition '
[DllImport("kernel32.dll", SetLastError=true)] public static extern bool AttachConsole(uint pid);
[DllImport("kernel32.dll")] public static extern bool FreeConsole();
[DllImport("kernel32.dll")] public static extern bool SetConsoleCtrlHandler(System.IntPtr h, bool add);
[DllImport("kernel32.dll")] public static extern bool GenerateConsoleCtrlEvent(uint e, uint group);'
[void][AquaGrief.Con]::FreeConsole()
if (-not [AquaGrief.Con]::AttachConsole($TargetPid)) { exit 1 }
[void][AquaGrief.Con]::SetConsoleCtrlHandler([IntPtr]::Zero, $true)
[void][AquaGrief.Con]::GenerateConsoleCtrlEvent(0, 0)
Start-Sleep -Milliseconds 800
exit 0
