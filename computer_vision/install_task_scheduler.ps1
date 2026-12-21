param(
    [Parameter(Mandatory = $true)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string]$CredentialsPath,
    [string]$ProjectId = "smart-customer-ecc66",
    [string]$CameraId = "minimarket-main",
    [string]$TaskName = "Smart Customer Computer Vision"
)
$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$launcher = Join-Path $scriptDir "run_smart_customer.ps1"
if (-not (Test-Path -LiteralPath $launcher)) { throw "Launcher not found: $launcher" }
$credentials = (Resolve-Path -LiteralPath $CredentialsPath).Path
$python = Join-Path (Split-Path -Parent $scriptDir) ".venv\Scripts\python.exe"
if (-not (Test-Path -LiteralPath $python)) { throw "Virtual environment not found at $python. Follow computer_vision/README.md first." }
# Only the path is stored; the service-account JSON remains outside Git.
$q = [char]34
$cvArgs = "--credentials $q$credentials$q --project-id $q$ProjectId$q --camera-id $q$CameraId$q"
$configDir = Join-Path $env:LOCALAPPDATA "SmartCustomer"
New-Item -ItemType Directory -Force -Path $configDir | Out-Null
$argsFile = Join-Path $configDir "cv-args.txt"
Set-Content -LiteralPath $argsFile -Value $cvArgs -Encoding UTF8
$currentUser = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File $q$launcher$q"
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $currentUser
$principal = New-ScheduledTaskPrincipal -UserId $currentUser -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Starts Smart Customer CV at user logon and keeps Firestore camera commands active." -Force | Out-Null
Write-Host "Task '$TaskName' registered for $currentUser."
Write-Host "Starting it now..."
Start-ScheduledTask -TaskName $TaskName
Write-Host "Done. Logs are written to computer_vision\logs."
