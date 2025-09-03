<#
Windows Update Pro-Admin Nuclear Repair Tool
Version: 2.0
Author: PJ
Purpose: Advanced Windows Update Reset + Diagnostic
#>

# --- Check Admin Rights ---
If (-NOT ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(`
    [Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "ERROR: This script must be run as Administrator!" -ForegroundColor Red
    Exit
}

# --- Logging Setup ---
$LogFile = "$env:SystemDrive\WU_ProRepair_$(Get-Date -Format yyyy-MM-dd_HH-mm-ss).log"
Start-Transcript -Path $LogFile -Force

Function Write-Log {
    param([string]$Message, [string]$Color = "White")
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Write-Host "[$timestamp] $Message" -ForegroundColor $Color
}

Write-Log "=== WINDOWS UPDATE PRO-ADMIN REPAIR START ===" Yellow

# --- Progress Bar Helper ---
Function Show-Progress {
    param([string]$Activity, [int]$Percent)
    Write-Progress -Activity $Activity -PercentComplete $Percent
}

# --- Step 1: Stop Services ---
$services = "wuauserv","bits","cryptsvc","msiserver","appidsvc","dosvc","TrustedInstaller"
$step = 0
foreach ($svc in $services) {
    $step++
    Show-Progress "Stopping services ($step of $($services.Count))" ($step / $services.Count * 100)
    if ((Get-Service -Name $svc -ErrorAction SilentlyContinue).Status -eq "Running") {
        Write-Log "Stopping service: $svc" Yellow
        Stop-Service -Name $svc -Force
    } else {
        Write-Log "Service $svc is already stopped" Green
    }
}

# --- Step 2: Clear BITS queue ---
Write-Log "Clearing BITS job queue..." Yellow
Start-Process bitsadmin -ArgumentList "/reset /allusers" -NoNewWindow -Wait

# --- Step 3: Delete Cache Folders ---
$paths = @(
    "$env:windir\SoftwareDistribution",
    "$env:windir\System32\catroot2",
    "$env:ProgramData\USOPrivate",
    "$env:ProgramData\USOShared",
    "$env:ProgramData\Microsoft\Network\Downloader",
    "$env:SystemDrive\$WINDOWS.~BT",
    "$env:SystemDrive\$WINDOWS.~WS"
)
foreach ($path in $paths) {
    if (Test-Path $path) {
        Write-Log "Removing: $path" Yellow
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $path
    } else {
        Write-Log "Folder not found: $path" Green
    }
}

# --- Step 4: Delete Pending Updates ---
$pendingFiles = @(
    "$env:windir\winsxs\pending.xml",
    "$env:windir\winsxs\cleanup.xml",
    "$env:windir\winsxs\poqexec.log"
)
foreach ($file in $pendingFiles) {
    if (Test-Path $file) {
        Write-Log "Deleting: $file" Yellow
        Remove-Item -Force -ErrorAction SilentlyContinue $file
    } else {
        Write-Log "File not found: $file" Green
    }
}

# --- Step 5: Reset Registry Keys ---
$regKeys = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate",
    "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate",
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\WindowsUpdate"
)
foreach ($key in $regKeys) {
    if (Test-Path $key) {
        Write-Log "Clearing registry key: $key" Yellow
        Remove-Item -Path $key -Recurse -Force -ErrorAction SilentlyContinue
    } else {
        Write-Log "Registry key not found: $key" Green
    }
}

# --- Step 6: Re-register DLLs ---
$dlls = @(
    "atl.dll","urlmon.dll","mshtml.dll","shdocvw.dll","browseui.dll","jscript.dll","vbscript.dll",
    "scrrun.dll","msxml.dll","msxml3.dll","msxml6.dll","actxprxy.dll","softpub.dll","wintrust.dll",
    "dssenh.dll","rsaenh.dll","gpkcsp.dll","sccbase.dll","slbcsp.dll","cryptdlg.dll","oleaut32.dll",
    "ole32.dll","shell32.dll","initpki.dll","wuapi.dll","wuaueng.dll","wuaueng1.dll","wucltui.dll",
    "wups.dll","wups2.dll","wuweb.dll","qmgr.dll","qmgrprxy.dll","wucltux.dll","muweb.dll",
    "wuwebv.dll","wudriver.dll","mssip32.dll","winhttp.dll","dhcpcsvc.dll","dhcpcsvc6.dll"
)
foreach ($dll in $dlls) {
    Write-Log "Registering: $dll" Yellow
    Start-Process regsvr32 -ArgumentList "/s $dll" -NoNewWindow -Wait
}

# --- Step 7: Reset Network ---
Write-Log "Resetting Winsock..." Yellow
netsh winsock reset
Write-Log "Resetting proxy..." Yellow
netsh winhttp reset proxy
Write-Log "Resetting TCP/IP..." Yellow
netsh int ip reset

# --- Step 8: Rebuild SoftwareDistribution ---
Write-Log "Rebuilding SoftwareDistribution folder..." Yellow
$sd = "$env:windir\SoftwareDistribution"
if (-not (Test-Path $sd)) { 
    New-Item -ItemType Directory -Path $sd | Out-Null
}
icacls $sd /grant administrators:F /t | Out-Null
icacls $sd /grant system:F /t | Out-Null

# --- Step 9: DISM ---
Write-Log "Running DISM /CheckHealth..." Yellow
DISM /Online /Cleanup-Image /CheckHealth
Write-Log "Running DISM /ScanHealth..." Yellow
DISM /Online /Cleanup-Image /ScanHealth
Write-Log "Running DISM /RestoreHealth..." Yellow
DISM /Online /Cleanup-Image /RestoreHealth

# --- Step 10: SFC ---
Write-Log "Running SFC scan #1..." Yellow
sfc /scannow
Write-Log "Running SFC scan #2..." Yellow
sfc /scannow

# --- Step 11: Restart Services ---
foreach ($svc in $services) {
    Write-Log "Starting service: $svc" Yellow
    Start-Service -Name $svc -ErrorAction SilentlyContinue
}

# --- Summary ---
Write-Log "=== WINDOWS UPDATE PRO-ADMIN REPAIR COMPLETE ===" Green
Write-Log "Log file saved to: $LogFile" Yellow

Stop-Transcript
