param([string]$TaskName = "Smart Customer Computer Vision")
$ErrorActionPreference = "Stop"
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
$argsFile = Join-Path $env:LOCALAPPDATA "SmartCustomer\cv-args.txt"
Remove-Item -LiteralPath $argsFile -Force -ErrorAction SilentlyContinue
Write-Host "Removed scheduled task '$TaskName' and its local launch configuration."
