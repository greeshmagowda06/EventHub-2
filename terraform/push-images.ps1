$ErrorActionPreference = "Stop"
$TerraformRoot = $PSScriptRoot
$ProjectRoot = Split-Path -Parent $TerraformRoot
$ssmInputPath = $null

function Get-TerraformOutput($Name) {
    $value = & terraform output -raw $Name
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($value)) {
        throw "Could not read Terraform output '$Name'. Apply the Terraform configuration first."
    }
    return $value.Trim()
}

function Invoke-CheckedCommand($Command, [string[]]$Arguments, $Description) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Description failed with exit code $LASTEXITCODE."
    }
}

try {
    foreach ($tool in @("aws", "docker", "terraform")) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "$tool is not installed or is not available in PATH."
        }
    }

    Push-Location $TerraformRoot
    try {
        $region = Get-TerraformOutput "aws_region"
        $instanceId = Get-TerraformOutput "instance_id"
        $backendRepository = Get-TerraformOutput "backend_ecr_repository"
        $frontendRepository = Get-TerraformOutput "frontend_ecr_repository"
        $registry = $backendRepository.Split("/")[0]
    } finally {
        Pop-Location
    }

    $backendImage = "${backendRepository}:latest"
    $frontendImage = "${frontendRepository}:latest"

    Write-Host "Authenticating to Amazon ECR..." -ForegroundColor Cyan
    & aws ecr get-login-password --region $region |
        & docker login --username AWS --password-stdin $registry
    if ($LASTEXITCODE -ne 0) {
        throw "ECR login failed with exit code $LASTEXITCODE."
    }

    Write-Host "Building and publishing EventHub backend image..." -ForegroundColor Cyan
    Invoke-CheckedCommand "docker" @(
        "build", "--platform", "linux/amd64",
        "--file", (Join-Path $ProjectRoot "backend\Dockerfile"),
        "--tag", $backendImage,
        (Join-Path $ProjectRoot "backend")
    ) "Backend image build"
    Invoke-CheckedCommand "docker" @("push", $backendImage) "Backend image push"

    Write-Host "Building and publishing EventHub frontend image..." -ForegroundColor Cyan
    Invoke-CheckedCommand "docker" @(
        "build", "--platform", "linux/amd64",
        "--file", (Join-Path $ProjectRoot "frontend\Dockerfile"),
        "--build-arg", "VITE_API_URL=/api",
        "--tag", $frontendImage,
        (Join-Path $ProjectRoot "frontend")
    ) "Frontend image build"
    Invoke-CheckedCommand "docker" @("push", $frontendImage) "Frontend image push"

    $ssmInputPath = [System.IO.Path]::GetTempFileName()
    $ssmRequest = @{
        InstanceIds  = @($instanceId)
        DocumentName = "AWS-RunShellScript"
        Comment      = "Restart EventHub after publishing images"
        Parameters   = @{
            commands = @("sudo systemctl restart eventhub-deploy.service")
        }
    }
    $ssmRequest | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath $ssmInputPath -Encoding ASCII

    Write-Host "Restarting EventHub deployment through Systems Manager..." -ForegroundColor Cyan
    $commandId = & aws ssm send-command `
        --region $region `
        --cli-input-json "file://$ssmInputPath" `
        --query "Command.CommandId" `
        --output text
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($commandId)) {
        throw "Images were pushed, but SSM could not restart the deployment. Connect using: aws ssm start-session --target $instanceId --region $region"
    }

    $commandStatus = "Pending"
    for ($attempt = 0; $attempt -lt 36; $attempt++) {
        Start-Sleep -Seconds 5
        $commandStatus = & aws ssm get-command-invocation `
            --region $region `
            --command-id $commandId `
            --instance-id $instanceId `
            --query "Status" `
            --output text 2>$null

        if ($LASTEXITCODE -ne 0) {
            continue
        }
        if ($commandStatus -eq "Success") {
            break
        }
        if ($commandStatus -in @("Cancelled", "TimedOut", "Failed", "Cancelling")) {
            throw "SSM deployment restart ended with status $commandStatus. Inspect the instance with: aws ssm start-session --target $instanceId --region $region"
        }
    }

    if ($commandStatus -ne "Success") {
        throw "SSM deployment restart did not finish in time. Check command $commandId in AWS Systems Manager."
    }

    $publicDns = Get-TerraformOutput "instance_public_dns"
    Write-Host "EventHub images deployed successfully: http://$publicDns" -ForegroundColor Green
} finally {
    if ($ssmInputPath -and (Test-Path -LiteralPath $ssmInputPath)) {
        Remove-Item -LiteralPath $ssmInputPath -Force
    }
}
