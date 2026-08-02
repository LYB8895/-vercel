[CmdletBinding()]
param(
    [string]$ProjectPath = "",
    [string]$RepoName = "",
    [ValidateSet("public", "private")]
    [string]$Visibility = "private",
    [string]$VercelProjectName = "",
    [string]$GitHubOrg = "",
    [string]$VercelScope = "",
    [switch]$OpenBrowser,
    [switch]$Force
)

$ErrorActionPreference = "Continue"

if (-not $ProjectPath) {
    $ProjectPath = Read-Host "请输入项目文件夹的完整路径，然后按回车"
}
if (-not $ProjectPath -or -not (Test-Path -LiteralPath $ProjectPath -PathType Container)) {
    Write-Host "项目文件夹不存在：$ProjectPath"
    exit 1
}
$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath).Path

Write-Host "==> Step 1: install missing tools"
try {
    & "$PSScriptRoot\setup-tools.ps1"
}
catch {
    Write-Host "[Error] 工具准备失败：$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
$env:Path = "$machinePath;$userPath;$env:Path"

Write-Host "==> Step 2: check GitHub login"
& gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "GitHub is not logged in. Please complete the browser login."
    & gh auth login
    & gh auth status *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "GitHub login failed."
        exit 1
    }
}

Write-Host "==> Step 3: check Vercel login"
& vercel whoami --non-interactive *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Vercel is not logged in. Please complete the browser login."
    & vercel login
    & vercel whoami --non-interactive *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Vercel login failed."
        exit 1
    }
}

Write-Host "==> Step 4: deploy to GitHub and Vercel"
& "$PSScriptRoot\deploy-to-vercel.ps1" `
    -ProjectPath $ProjectPath `
    -RepoName $RepoName `
    -Visibility $Visibility `
    -VercelProjectName $VercelProjectName `
    -GitHubOrg $GitHubOrg `
    -VercelScope $VercelScope `
    -Force:$Force `
    -OpenBrowser:$OpenBrowser
if ($LASTEXITCODE -ne 0) {
    Write-Host "Deployment script failed."
    exit 1
}
