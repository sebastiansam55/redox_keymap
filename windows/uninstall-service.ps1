<#
.SYNOPSIS
    Stop and remove the QMK HID clipboard/TOTP logon task created by install-service.ps1.
    Leaves your qmk_buttons.json and log file in place.
#>
[CmdletBinding()]
param([string]$TaskName = "QMK HID Clipboard")

$ErrorActionPreference = "Stop"
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    Write-Host "Removed scheduled task '$TaskName'."
} else {
    Write-Host "Scheduled task '$TaskName' is not installed."
}
