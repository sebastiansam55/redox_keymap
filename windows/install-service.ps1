<#
.SYNOPSIS
    Install the QMK HID clipboard/TOTP daemon as a per-user logon task on Windows.

.DESCRIPTION
    Windows equivalent of qmk-hid-clipboard.service (systemd --user unit).

    A real Windows Service runs in session 0 and cannot read the logged-in
    user's clipboard, so - like a systemd *user* unit tied to
    graphical-session.target - this registers a Scheduled Task that:
      * starts at your logon (and right now),
      * runs hidden under pythonw.exe as you, non-elevated,
      * restarts the daemon 5 s after a crash (via qmk_hid_service.pyw),
      * never times out and keeps running on battery.

    The daemon answers TYPCLIP clipboard requests, runs HIDB_N button actions
    and sends the 0x06 time sync every 10 s that KC_TOTP needs.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File windows\install-service.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File windows\install-service.ps1 -DebugLog
#>
[CmdletBinding()]
param(
    [string]$Vid        = "0x4D44",
    [string]$Productid  = "0x5244",
    [int]   $TimeoutMs  = 8000,
    [string]$ConfigPath = (Join-Path $env:USERPROFILE ".config\qmk_buttons.json"),
    [string]$LogPath    = (Join-Path $env:LOCALAPPDATA "qmk_hid\daemon.log"),
    [string]$PythonW    = "",
    [string]$TaskName   = "QMK HID Clipboard",
    [switch]$DebugLog
)

$ErrorActionPreference = "Stop"
$RepoRoot   = Split-Path -Parent $PSScriptRoot
$Supervisor = Join-Path $PSScriptRoot "qmk_hid_service.pyw"

# --- Locate pythonw.exe -----------------------------------------------------
if (-not $PythonW) {
    $py = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($py) {
        # Ask Python itself, so we skip the Microsoft Store alias stub.
        $exe = & $py.Source -c "import sys; print(sys.executable)" 2>$null
        if ($exe) { $PythonW = Join-Path (Split-Path -Parent $exe) "pythonw.exe" }
    }
}
if (-not $PythonW -or -not (Test-Path $PythonW)) {
    throw "pythonw.exe not found. Install Python 3.10+ from python.org or pass -PythonW <path>."
}
$PythonExe = Join-Path (Split-Path -Parent $PythonW) "python.exe"
Write-Host "Python : $PythonW"

# --- Dependencies -----------------------------------------------------------
& $PythonExe -c "import hid" 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Installing hidapi (pip install --user hidapi)..."
    & $PythonExe -m pip install --user hidapi
    if ($LASTEXITCODE -ne 0) { throw "pip install hidapi failed." }
}

# --- Button config ----------------------------------------------------------
if (-not (Test-Path $ConfigPath)) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $ConfigPath) | Out-Null
    Copy-Item (Join-Path $PSScriptRoot "qmk_buttons.windows.example.json") $ConfigPath
    Write-Host "Config : created $ConfigPath from the Windows example"
} else {
    Write-Host "Config : $ConfigPath"
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $LogPath) | Out-Null
Write-Host "Log    : $LogPath"

# --- Scheduled task ---------------------------------------------------------
$argList = @(
    "`"$Supervisor`"",
    "--vid", $Vid,
    "--pid", $Productid,
    "--timeout", $TimeoutMs,
    "--wait",
    "--log-file", "`"$LogPath`""
)
if ($DebugLog) { $argList += "--debug" }
$argList += @("listen", "--config", "`"$ConfigPath`"")

$user = "$env:USERDOMAIN\$env:USERNAME"
$action    = New-ScheduledTaskAction -Execute $PythonW -Argument ($argList -join " ") -WorkingDirectory $RepoRoot
$trigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings  = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
    -MultipleInstances IgnoreNew -StartWhenAvailable

if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Principal $principal -Settings $settings `
    -Description "QMK Redox Raw HID daemon: clipboard typing (TYPCLIP), HIDB buttons, TOTP time sync." | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Host ""
Write-Host "Installed and started scheduled task '$TaskName'."
Write-Host "  Status : Get-ScheduledTask -TaskName '$TaskName' | Get-ScheduledTaskInfo"
Write-Host "  Logs   : Get-Content '$LogPath' -Wait -Tail 50"
Write-Host "  Stop   : Stop-ScheduledTask -TaskName '$TaskName'"
Write-Host "  Remove : windows\uninstall-service.ps1"
