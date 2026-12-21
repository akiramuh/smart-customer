param([string]$TaskName = "Smart Customer Computer Vision")
$ErrorActionPreference = "Stop"
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
[Environment]::SetEnvironmentVariable("SMART_CUSTOMER_CV_ARGS", $null, "User")
Write-Host "Removed scheduled task '$TaskName' and its per-user arguments."
