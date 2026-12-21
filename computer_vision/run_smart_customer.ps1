# Smart Customer CV launcher for Windows Task Scheduler.
$ErrorActionPreference = "Stop"
$computerVisionDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $computerVisionDir
$python = Join-Path $repoRoot ".venv\Scripts\python.exe"
$entryPoint = Join-Path $computerVisionDir "count_customers.py"
$logDir = Join-Path $computerVisionDir "logs"
$configDir = Join-Path $env:LOCALAPPDATA "SmartCustomer"
$argsFile = Join-Path $configDir "cv-args.txt"
if (-not (Test-Path -LiteralPath $python)) { throw "Python virtual environment not found: $python" }
if (-not (Test-Path -LiteralPath $entryPoint)) { throw "Entry point not found: $entryPoint" }
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$logFile = Join-Path $logDir ("smart-customer-cv-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".log")
Set-Location -LiteralPath $repoRoot
"[$(Get-Date -Format o)] Starting Smart Customer CV." | Out-File $logFile -Encoding utf8
"Python: $python" | Out-File $logFile -Append -Encoding utf8
"Arguments file: $argsFile" | Out-File $logFile -Append -Encoding utf8
try {
    $cvArgs = @()
    if (Test-Path -LiteralPath $argsFile) {
        $argumentLine = Get-Content -LiteralPath $argsFile -Raw
        $cvArgs = $argumentLine -split ' (?=(?:[^"]*"[^"]*")*[^"]*$)' | ForEach-Object { $_.Trim('"') } | Where-Object { $_ -ne "" }
    }
    & $python -u $entryPoint @cvArgs *>> $logFile
    $exitCode = $LASTEXITCODE
    "[$(Get-Date -Format o)] CV exited with code $exitCode." | Out-File $logFile -Append -Encoding utf8
    exit $exitCode
} catch {
    "[$(Get-Date -Format o)] Launcher error: $_" | Out-File $logFile -Append -Encoding utf8
    exit 1
}
