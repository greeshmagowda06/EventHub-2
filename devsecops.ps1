# EventHub DevSecOps Terminal Interface
$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$ReportDir = Join-Path $Root "reports\devsecops"
$script:ServerProcesses = @()

function Test-ToolAvailable($Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Get-ListeningProcesses($Port) {
    return @(Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
}

function Stop-AppServers {
    if ($script:ServerProcesses.Count -eq 0) {
        Write-Host "`nNo EventHub servers launched by this script are being tracked." -ForegroundColor Yellow
        return
    }

    Write-Host "`nStopping EventHub servers launched by this script..." -ForegroundColor Yellow
    foreach ($process in $script:ServerProcesses) {
        $runningProcess = Get-Process -Id $process.Id -ErrorAction SilentlyContinue
        if ($runningProcess) {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        }
    }
    $script:ServerProcesses = @()
    Write-Host "Managed EventHub server processes stopped." -ForegroundColor Green
}

function Wait-ForEndpoint($Uri, $ProcessId, $Label, $TimeoutSeconds = 60) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $process = Get-Process -Id $ProcessId -ErrorAction SilentlyContinue
        if (-not $process) {
            Write-Host "$Label exited before becoming available." -ForegroundColor Red
            return $false
        }

        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri $Uri -TimeoutSec 3
            if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 400) {
                Write-Host "$Label is available at $Uri" -ForegroundColor Green
                return $true
            }
        } catch {
            Start-Sleep -Seconds 2
        }
    }

    Write-Host "$Label did not become available at $Uri within $TimeoutSeconds seconds." -ForegroundColor Red
    return $false
}

function Start-EventHubServers {
    Stop-AppServers

    $backendPath = Join-Path $Root "backend"
    $frontendPath = Join-Path $Root "frontend"
    $vitePath = Join-Path $frontendPath "node_modules\vite\bin\vite.js"

    foreach ($path in @(
        (Join-Path $backendPath "server.js"),
        $vitePath
    )) {
        if (-not (Test-Path -LiteralPath $path)) {
            Write-Host "Required project file or dependency is missing: $path" -ForegroundColor Red
            return
        }
    }

    if (-not (Test-Path -LiteralPath (Join-Path $backendPath ".env"))) {
        Write-Host "backend/.env is missing. Create it from backend/.env.example and configure MongoDB and JWT_SECRET first." -ForegroundColor Red
        return
    }

    foreach ($port in @(5000, 5173)) {
        $listeners = Get-ListeningProcesses $port
        if ($listeners.Count -gt 0) {
            $owners = ($listeners | Select-Object -ExpandProperty OwningProcess -Unique) -join ", "
            Write-Host "Port $port is already in use by PID(s) $owners. No existing process was stopped." -ForegroundColor Red
            return
        }
    }

    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node) {
        Write-Host "Node.js is not available in PATH." -ForegroundColor Red
        return
    }

    try {
        Write-Host "`nStarting EventHub backend..." -ForegroundColor Cyan
        $backendProcess = Start-Process `
            -FilePath $node.Source `
            -ArgumentList @("server.js") `
            -WorkingDirectory $backendPath `
            -PassThru
        $script:ServerProcesses += $backendProcess

        if (-not (Wait-ForEndpoint "http://127.0.0.1:5000/api/health" $backendProcess.Id "Backend")) {
            Stop-AppServers
            return
        }

        Write-Host "Starting EventHub frontend..." -ForegroundColor Cyan
        $frontendProcess = Start-Process `
            -FilePath $node.Source `
            -ArgumentList @("`"$vitePath`"", "--host", "127.0.0.1") `
            -WorkingDirectory $frontendPath `
            -PassThru
        $script:ServerProcesses += $frontendProcess

        if (-not (Wait-ForEndpoint "http://127.0.0.1:5173" $frontendProcess.Id "Frontend")) {
            Stop-AppServers
            return
        }

        Write-Host "`nEventHub is running: frontend http://localhost:5173, backend http://localhost:5000" -ForegroundColor Green
    } catch {
        Write-Host "Could not start EventHub: $($_.Exception.Message)" -ForegroundColor Red
        Stop-AppServers
    }
}

function New-ReportDirectory {
    if (-not (Test-Path -LiteralPath $ReportDir)) {
        New-Item -ItemType Directory -Path $ReportDir -Force | Out-Null
    }
}

function Run-Semgrep {
    if (-not (Test-ToolAvailable "semgrep")) {
        Write-Host "Semgrep is not installed or is not available in PATH." -ForegroundColor Red
        return $false
    }

    New-ReportDirectory
    $jsonReport = Join-Path $ReportDir "semgrep.json"
    $textReport = Join-Path $ReportDir "semgrep.txt"

    Write-Host "`nRunning Semgrep on EventHub..." -ForegroundColor Cyan
    Push-Location $Root
    try {
        & semgrep scan `
            --config auto `
            --config semgrep-rules/ `
            --exclude node_modules `
            --exclude dist `
            --exclude build `
            --exclude reports `
            --exclude .env `
            --no-git-ignore `
            --error `
            --json `
            --output $jsonReport `
            .
        $scanExitCode = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    $findingCount = 0
    if (-not (Test-Path -LiteralPath $jsonReport)) {
        Write-Host "Semgrep did not create its JSON report." -ForegroundColor Red
        return $false
    }
    try {
        $report = Get-Content -Raw -LiteralPath $jsonReport | ConvertFrom-Json
        if ($null -eq $report.results) {
            Write-Host "Semgrep JSON report is missing the results field." -ForegroundColor Red
            return $false
        }
        $findingCount = @($report.results).Count
    } catch {
        Write-Host "Could not parse the Semgrep JSON report: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    $status = if ($scanExitCode -eq 0 -and $findingCount -eq 0) { "Passed" } else { "Review required" }
    @(
        "EventHub Semgrep scan"
        "Completed: $(Get-Date -Format o)"
        "Status: $status"
        "Findings: $findingCount"
        "Semgrep exit code: $scanExitCode"
        "JSON report: $jsonReport"
    ) | Set-Content -LiteralPath $textReport -Encoding UTF8

    Write-Host "Semgrep findings: $findingCount. Reports: $jsonReport and $textReport" -ForegroundColor $(if ($status -eq "Passed") { "Green" } else { "Yellow" })
    return ($scanExitCode -eq 0 -and $findingCount -eq 0)
}

function Run-TruffleHog {
    if (-not (Test-ToolAvailable "trufflehog")) {
        Write-Host "TruffleHog is not installed or is not available in PATH." -ForegroundColor Red
        return $false
    }

    New-ReportDirectory
    $jsonReport = Join-Path $ReportDir "trufflehog.json"
    $textReport = Join-Path $ReportDir "trufflehog.txt"
    $config = Join-Path $Root "trufflehog-rules\jwt-fallback-secret.yml"
    $excludePaths = Join-Path $Root ".trufflehog-ignore"

    if (-not (Test-Path -LiteralPath $config) -or -not (Test-Path -LiteralPath $excludePaths)) {
        Write-Host "TruffleHog configuration or exclusion file is missing." -ForegroundColor Red
        return $false
    }

    Write-Host "`nRunning TruffleHog on EventHub (results are saved locally)..." -ForegroundColor Cyan
    Push-Location $Root
    try {
        & trufflehog filesystem . `
            "--exclude-paths=$excludePaths" `
            "--config=$config" `
            --no-verification `
            --json |
            Set-Content -LiteralPath $jsonReport -Encoding UTF8
        $scanExitCode = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    $findingCount = 0
    if (Test-Path -LiteralPath $jsonReport) {
        foreach ($line in Get-Content -LiteralPath $jsonReport) {
            if ([string]::IsNullOrWhiteSpace($line)) {
                continue
            }
            try {
                $finding = $line | ConvertFrom-Json
                if ($finding.SourceMetadata) {
                    $findingCount++
                }
            } catch {
                Write-Host "Could not parse a TruffleHog JSON record. Review the saved report." -ForegroundColor Red
                return $false
            }
        }
    }

    $status = if ($scanExitCode -eq 0 -and $findingCount -eq 0) { "Passed" } else { "Review required" }
    @(
        "EventHub TruffleHog scan"
        "Completed: $(Get-Date -Format o)"
        "Status: $status"
        "Findings: $findingCount"
        "TruffleHog exit code: $scanExitCode"
        "JSON report: $jsonReport"
        "Review findings locally; do not commit scan output."
    ) | Set-Content -LiteralPath $textReport -Encoding UTF8

    Write-Host "TruffleHog findings: $findingCount. Reports: $jsonReport and $textReport" -ForegroundColor $(if ($status -eq "Passed") { "Green" } else { "Yellow" })
    return ($scanExitCode -eq 0 -and $findingCount -eq 0)
}

function Run-Trivy {
    if (-not (Test-ToolAvailable "trivy")) {
        Write-Host "Trivy is not installed or is not available in PATH." -ForegroundColor Red
        return $false
    }

    New-ReportDirectory
    $jsonReport = Join-Path $ReportDir "trivy-filesystem.json"
    $textReport = Join-Path $ReportDir "trivy-filesystem.txt"

    Write-Host "`nRunning Trivy vulnerability and misconfiguration scan on EventHub..." -ForegroundColor Cyan
    Push-Location $Root
    try {
        & trivy `
            --config (Join-Path $Root "trivy\trivy.yaml") `
            fs `
            --format json `
            --output $jsonReport `
            .
        $scanExitCode = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    if (-not (Test-Path -LiteralPath $jsonReport)) {
        Write-Host "Trivy did not create its JSON report." -ForegroundColor Red
        return $false
    }

    try {
        $report = Get-Content -Raw -LiteralPath $jsonReport | ConvertFrom-Json
        if ($null -eq $report.Results) {
            Write-Host "Trivy JSON report is missing the Results field." -ForegroundColor Red
            return $false
        }

        $findingCount = 0
        foreach ($result in @($report.Results)) {
            foreach ($finding in @($result.Vulnerabilities) + @($result.Misconfigurations)) {
                if ($finding -and $finding.Severity -in @("HIGH", "CRITICAL")) {
                    $findingCount++
                }
            }
        }
    } catch {
        Write-Host "Could not parse the Trivy JSON report: $($_.Exception.Message)" -ForegroundColor Red
        return $false
    }

    $status = if ($scanExitCode -eq 0 -and $findingCount -eq 0) { "Passed" } else { "Review required" }
    @(
        "EventHub Trivy filesystem scan"
        "Completed: $(Get-Date -Format o)"
        "Status: $status"
        "High/critical findings: $findingCount"
        "Trivy exit code: $scanExitCode"
        "JSON report: $jsonReport"
    ) | Set-Content -LiteralPath $textReport -Encoding UTF8

    Write-Host "Trivy high/critical findings: $findingCount. Reports: $jsonReport and $textReport" -ForegroundColor $(if ($status -eq "Passed") { "Green" } else { "Yellow" })
    return ($scanExitCode -eq 0 -and $findingCount -eq 0)
}

function Start-DockerCompose {
    if (-not (Test-ToolAvailable "docker")) {
        Write-Host "Docker is not installed or is not available in PATH." -ForegroundColor Red
        return
    }

    Write-Host "`nStarting EventHub Docker Compose stack..." -ForegroundColor Cyan
    & docker compose up --build --detach
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Compose startup requested. Check service health with: docker compose ps" -ForegroundColor Green
    } else {
        Write-Host "Docker Compose failed with exit code $LASTEXITCODE." -ForegroundColor Red
    }
}

function Stop-DockerCompose {
    if (-not (Test-ToolAvailable "docker")) {
        Write-Host "Docker is not installed or is not available in PATH." -ForegroundColor Red
        return
    }

    Write-Host "`nStopping the EventHub Docker Compose stack..." -ForegroundColor Yellow
    & docker compose down
    if ($LASTEXITCODE -eq 0) {
        Write-Host "EventHub Compose containers stopped. Persistent volumes were retained." -ForegroundColor Green
    } else {
        Write-Host "Docker Compose failed with exit code $LASTEXITCODE." -ForegroundColor Red
    }
}

function Show-Menu {
    Clear-Host
    Write-Host "=====================================================" -ForegroundColor Cyan
    Write-Host "          EVENTHUB DEVSECOPS TERMINAL                " -ForegroundColor White
    Write-Host "=====================================================" -ForegroundColor Cyan
    Write-Host "  [1] Start local EventHub backend and frontend"
    Write-Host "  [2] Stop local servers started by this script"
    Write-Host "-----------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [3] Run Semgrep SAST"
    Write-Host "  [4] Run TruffleHog secret scan"
    Write-Host "  [5] Run all security scans"
    Write-Host "-----------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [6] Start Docker Compose stack"
    Write-Host "  [7] Stop Docker Compose stack (keeps database volume)"
    Write-Host "  [8] Run Trivy vulnerability and misconfiguration scan"
    Write-Host "  [Q] Quit"
    Write-Host "=====================================================" -ForegroundColor Cyan
}

do {
    Show-Menu
    $choice = (Read-Host "Select an option").Trim().ToUpperInvariant()
    switch ($choice) {
        "1" { Start-EventHubServers }
        "2" { Stop-AppServers }
        "3" { [void](Run-Semgrep) }
        "4" { [void](Run-TruffleHog) }
        "5" {
            $semgrepPassed = Run-Semgrep
            $truffleHogPassed = Run-TruffleHog
            $trivyPassed = Run-Trivy
            if ($semgrepPassed -and $truffleHogPassed -and $trivyPassed) {
                Write-Host "`nAll security scans passed." -ForegroundColor Green
            } else {
                Write-Host "`nOne or more security scans need review." -ForegroundColor Yellow
            }
        }
        "6" { Start-DockerCompose }
        "7" { Stop-DockerCompose }
        "8" { [void](Run-Trivy) }
        "Q" { break }
        default { Write-Host "Invalid selection." -ForegroundColor Red }
    }
    if ($choice -ne "Q") {
        Write-Host ""
        Read-Host "Press Enter to return to menu" | Out-Null
    }
} while ($choice -ne "Q")