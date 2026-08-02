$ErrorActionPreference = "Continue"

function Refresh-Path {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machinePath;$userPath;$env:Path"
}

function Fail([string]$Text) {
    Write-Host "[Error] $Text" -ForegroundColor Red
    throw $Text
}

$NeedInstall = $false
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { $NeedInstall = $true }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { $NeedInstall = $true }
if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) { $NeedInstall = $true }

if ($NeedInstall) {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Fail "winget 未安装。请先从 https://aka.ms/getwinget 安装 winget，或手动安装 Git、GitHub CLI 和 Node.js。"
    }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "==> Installing Git for Windows"
    winget install --id Git.Git -e --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { Fail "Git 安装失败（winget 退出码 $LASTEXITCODE）。" }
    Refresh-Path
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Fail "Git 安装后仍未找到，请重启终端再试。" }
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "==> Installing GitHub CLI"
    winget install --id GitHub.cli -e --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { Fail "GitHub CLI 安装失败（winget 退出码 $LASTEXITCODE）。" }
    Refresh-Path
    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { Fail "GitHub CLI 安装后仍未找到，请重启终端再试。" }
}

if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Write-Host "==> Installing Node.js LTS"
    winget install --id OpenJS.NodeJS.LTS -e --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { Fail "Node.js 安装失败（winget 退出码 $LASTEXITCODE）。" }
    Refresh-Path
    if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) {
        Fail "Node.js 安装后仍未找到，请重启终端再试。"
    }
}

if (-not (Get-Command vercel -ErrorAction SilentlyContinue)) {
    Write-Host "==> Installing Vercel CLI"
    npm install -g vercel
    if ($LASTEXITCODE -ne 0) { Fail "Vercel CLI 安装失败（npm 退出码 $LASTEXITCODE）。" }
    Refresh-Path
    if (-not (Get-Command vercel -ErrorAction SilentlyContinue)) {
        Fail "Vercel CLI 安装后仍未找到，请重启终端再试。"
    }
}

Write-Host ""
Write-Host "Tools are ready."
Write-Host "Next, the one-click script will check GitHub and Vercel login."
