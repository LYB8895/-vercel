# One-click deploy: local web project -> GitHub -> Vercel -> public URL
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

trap {
    Write-Host "[Error] 部署失败：$($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

function Write-Step([string]$Text) {
    Write-Host "`n==> $Text" -ForegroundColor Cyan
}

function Stop-Script([string]$Text) {
    throw $Text
}

function Read-ConfigFile([string]$Path) {
    $Config = @{}
    foreach ($Line in Get-Content -LiteralPath $Path) {
        if ($Line -match '^\s*([A-Za-z0-9_-]+)\s*=\s*(.+?)\s*$') {
            $Config[$Matches[1]] = $Matches[2].Trim()
        }
    }
    return $Config
}

function Get-ProjectFiles([string]$Root, [string[]]$SkipDirs) {
    $Items = Get-ChildItem -LiteralPath $Root -Force -ErrorAction SilentlyContinue
    foreach ($Item in $Items) {
        if ($Item.PSIsContainer) {
            if ($Item.Name -notin $SkipDirs) {
                Get-ProjectFiles $Item.FullName $SkipDirs
            }
        }
        else {
            $Item
        }
    }
}

function Test-SensitiveFiles([string]$ProjectPath) {
    $SensitiveDirs = @('node_modules', '.git', 'dist', 'build', 'out', '.next', '.vercel', 'target', 'bin', 'obj', 'vendor')
    $NamePatterns = @(
        '\.env$',
        '\.env\.[^.]+$',
        '\.pem$',
        '\.key$',
        '\.p12$',
        '\.pfx$',
        '\.p8$',
        '\.ppk$',
        '\.jks$',
        '\.keystore$',
        '\.secret$',
        '\.netrc$',
        '\.npmrc$',
        '^id_rsa$',
        '^id_dsa$',
        '^id_ed25519$',
        '^credentials\.json$',
        '^service[-_]account.*\.json$',
        '^client_secret.*\.json$'
    )
    $ContentPatterns = @(
        'gh[oprsu]_[A-Za-z0-9]{20,}',
        'github_pat_[A-Za-z0-9_]{20,}',
        'AKIA[0-9A-Z]{16}',
        '-----BEGIN [A-Z ]*PRIVATE KEY-----',
        'sk-[A-Za-z0-9]{20,}',
        'AIza[0-9A-Za-z_-]{35}',
        'ya29\.[0-9A-Za-z_-]{20,}'
    )
    $TextExtensions = @('.env', '.txt', '.json', '.yml', '.yaml', '.ini', '.config', '.js', '.mjs', '.cjs', '.ts', '.tsx', '.jsx', '.py', '.rb', '.php', '.sh', '.ps1', '.bat', '.cmd', '.properties', '.toml', '.xml', '.html', '.css', '.md')
    $Found = @()

    foreach ($File in Get-ProjectFiles $ProjectPath $SensitiveDirs) {
        $Name = $File.Name
        if ($Name -match '^\.env\.(example|sample|template)$') {
            continue
        }

        foreach ($Pattern in $NamePatterns) {
            if ($Name -match $Pattern) {
                $Found += "敏感文件名: $($File.FullName)"
                break
            }
        }

        if ($File.Extension -in $TextExtensions -and $File.Length -gt 0 -and $File.Length -le 524288) {
            try {
                $Text = [System.IO.File]::ReadAllText($File.FullName)
                foreach ($Pattern in $ContentPatterns) {
                    if ($Text -match $Pattern) {
                        $Found += "疑似密钥: $($File.FullName) (匹配 $Pattern)"
                        break
                    }
                }
            }
            catch { }
        }
    }

    return $Found
}

if (-not $ProjectPath) {
    $ProjectPath = Read-Host "Enter the full path of your project folder"
}

if (-not $ProjectPath -or -not (Test-Path -LiteralPath $ProjectPath -PathType Container)) {
    Stop-Script "Project folder not found: $ProjectPath"
}

$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath).Path
$FolderName = Split-Path -Path $ProjectPath -Leaf

$HomePage = Join-Path $ProjectPath "index.html"
$HomePageAlt = Join-Path $ProjectPath "index.htm"
if (-not (Test-Path -LiteralPath $HomePage) -and -not (Test-Path -LiteralPath $HomePageAlt)) {
    Write-Host "[Error] 项目文件夹里没有首页文件 index.html（或 index.htm）。" -ForegroundColor Red
    Write-Host "Vercel 打开网址时默认找 index.html，缺少首页会导致部署后打不开。" -ForegroundColor Red
    Write-Host "当前文件夹里的内容："
    Get-ChildItem -LiteralPath $ProjectPath -Force | ForEach-Object { Write-Host "  - $($_.Name)" }
    exit 1
}

$ConfigFile = Join-Path $ProjectPath ".vercel-deploy"
$Config = @{}
if (Test-Path -LiteralPath $ConfigFile) {
    $Config = Read-ConfigFile $ConfigFile
}

if ($Config.ContainsKey('RepoName') -and -not $RepoName) {
    $RepoName = $Config['RepoName']
}
if ($Config.ContainsKey('VercelProjectName') -and -not $VercelProjectName) {
    $VercelProjectName = $Config['VercelProjectName']
}
if ($Config.ContainsKey('Visibility') -and $Config['Visibility'] -match '^(public|private)$') {
    $Visibility = $Config['Visibility']
}
if ($Config.ContainsKey('GitHubOrg') -and -not $GitHubOrg) {
    $GitHubOrg = $Config['GitHubOrg']
}
if ($Config.ContainsKey('VercelScope') -and -not $VercelScope) {
    $VercelScope = $Config['VercelScope']
}
if ($Config.ContainsKey('Force') -and $Config['Force'] -match '^(1|true|yes)$') {
    $Force = $true
}
if ($Config.ContainsKey('OpenBrowser')) {
    if ($Config['OpenBrowser'] -match '^(1|true|yes)$') {
        $OpenBrowser = $true
    }
    elseif ($Config['OpenBrowser'] -match '^(0|false|no)$') {
        $OpenBrowser = $false
    }
}

if (-not $RepoName) { $RepoName = $FolderName }
if (-not $VercelProjectName) { $VercelProjectName = $RepoName }

$RepoName = ($RepoName.Trim() -replace '[^A-Za-z0-9_.-]', '-') -replace '^-+', '' -replace '-+$', ''
$VercelProjectName = ($VercelProjectName.Trim().ToLower() -replace '[^a-z0-9-]', '-') -replace '^-+', '' -replace '-+$', ''

if (-not $RepoName) {
    $Sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $Hash = [BitConverter]::ToString($Sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($FolderName)))
    }
    finally {
        $Sha.Dispose()
    }
    $Suffix = (($Hash -replace '-', '').Substring(0, 6)).ToLowerInvariant()
    $RepoName = "my-app-$Suffix"
}
if (-not $VercelProjectName) {
    $VercelProjectName = $RepoName
}

if ($Visibility -eq "public" -and -not $Force) {
    Write-Host "GitHub 仓库将创建为 public（公开），代码会被任何人看到。" -ForegroundColor Yellow
    $Answer = Read-Host "输入 yes 继续，其他任意键取消"
    if ($Answer -ne "yes") {
        Stop-Script "已取消部署。"
    }
}

Write-Step "Checking sensitive files"
$SensitiveFound = Test-SensitiveFiles $ProjectPath
if ($SensitiveFound.Count -gt 0) {
    Write-Host "[Error] 检测到可能包含密钥或敏感信息的文件，已停止部署。" -ForegroundColor Red
    $SensitiveFound | ForEach-Object { Write-Host "  - $_" }
    Write-Host "请先把这些文件移出项目或加入 .gitignore，并确认它们没有被 Git 跟踪过。" -ForegroundColor Yellow
    exit 1
}

$git = Get-Command git -ErrorAction SilentlyContinue
$gh = Get-Command gh -ErrorAction SilentlyContinue
$vercel = Get-Command vercel -ErrorAction SilentlyContinue

if (-not $git) {
    Stop-Script "Git is not installed. Install Git for Windows first, then run this script again."
}
if (-not $gh) {
    Stop-Script "GitHub CLI is not installed. Run: winget install --id GitHub.cli -e, then run: gh auth login"
}
if (-not $vercel) {
    Stop-Script "Vercel CLI is not installed. Install Node.js, then run: npm install -g vercel, then run: vercel login"
}

Write-Step "Checking GitHub login"
& gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "GitHub is not logged in. Starting login..." -ForegroundColor Yellow
    & gh auth login
    & gh auth status *> $null
    if ($LASTEXITCODE -ne 0) { Stop-Script "GitHub login failed." }
}

Write-Step "Checking Vercel login"
& vercel whoami --non-interactive *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Vercel is not logged in. Starting login..." -ForegroundColor Yellow
    & vercel login
    & vercel whoami --non-interactive *> $null
    if ($LASTEXITCODE -ne 0) { Stop-Script "Vercel login failed." }
}

$Owner = (& gh api user -q .login).Trim()
if (-not $Owner) { Stop-Script "Could not read your GitHub username." }
$GitHubTarget = if ($GitHubOrg) { $GitHubOrg } else { $Owner }

Write-Step "Preparing local Git repository"
Push-Location -LiteralPath $ProjectPath
try {
    $TargetRemote = "https://github.com/$GitHubTarget/$RepoName.git"

    if (-not (Test-Path -LiteralPath ".git")) {
        & git init -b main
        if ($LASTEXITCODE -ne 0) { throw "git init failed" }
    }
    else {
        $ExistingRemote = & git remote get-url origin 2>$null
        if ($ExistingRemote) { $ExistingRemote = $ExistingRemote.Trim() }
        $CommitCount = & git rev-list --count HEAD 2>$null
        if ($CommitCount) { $CommitCount = $CommitCount.Trim() }

        $HistoryNote = ""
        if ($ExistingRemote -and $ExistingRemote -ne $TargetRemote) {
            $HistoryNote += "当前 origin: $ExistingRemote`n"
        }
        if (-not $ExistingRemote -and $CommitCount -and [int]$CommitCount -gt 1) {
            $HistoryNote += "已有提交数: $CommitCount，但没有配置 origin。`n"
        }
        if ($CommitCount -and [int]$CommitCount -gt 10) {
            $HistoryNote += "已有提交数: $CommitCount（历史较长）。`n"
        }

        if ($HistoryNote -and -not $Force) {
            Write-Host "该文件夹已有 Git 历史。" -ForegroundColor Yellow
            Write-Host ($HistoryNote.TrimEnd())
            Write-Host "继续会把这些历史一起推送到 GitHub 仓库 $GitHubTarget/$RepoName。" -ForegroundColor Yellow
            $Answer = Read-Host "输入 yes 继续，其他任意键取消"
            if ($Answer -ne "yes") {
                Stop-Script "已取消部署。"
            }
        }
    }

    $GitIgnore = Join-Path $ProjectPath ".gitignore"
    $GitIgnoreEntries = @(
        "node_modules/", "dist/", ".next/", "out/", ".vercel/", "*.log",
        ".env", ".env.*", "!.env.example", "!.env.sample", "!.env.template",
        "*.pem", "*.key", "*.p12", "*.pfx", "*.p8", "*.ppk", "*.jks", "*.keystore",
        "*.secret", ".netrc", ".npmrc", "credentials.json", "service-account*.json", "client_secret*.json"
    )
    $ExistingLines = @()
    if (Test-Path -LiteralPath $GitIgnore) {
        $ExistingLines = @(Get-Content -LiteralPath $GitIgnore)
    }
    $Missing = @()
    foreach ($Entry in $GitIgnoreEntries) {
        if ($ExistingLines -notcontains $Entry) {
            $Missing += $Entry
        }
    }
    if ($Missing.Count -gt 0) {
        @($ExistingLines) + $Missing | Set-Content -LiteralPath $GitIgnore -Encoding UTF8
    }

    if (-not (& git config user.name)) {
        & git config user.name $Owner
    }
    if (-not (& git config user.email)) {
        & git config user.email "$Owner@users.noreply.github.com"
    }

    & git add -A
    if ($LASTEXITCODE -ne 0) { throw "git add failed" }

    $Changes = (& git status --porcelain)
    if ($Changes) {
        & git commit -m "deploy: $RepoName"
        if ($LASTEXITCODE -ne 0) { throw "git commit failed" }
    }
    & git branch -M main
    if ($LASTEXITCODE -ne 0) { throw "git branch rename failed" }
}
finally {
    Pop-Location
}

Write-Step "Creating or updating GitHub repository"
Push-Location -LiteralPath $ProjectPath
try {
    & gh repo view "$GitHubTarget/$RepoName" *> $null
    $RepoExists = ($LASTEXITCODE -eq 0)

    if ($RepoExists) {
        Write-Host "GitHub repository already exists: $GitHubTarget/$RepoName"
        & git remote get-url origin *> $null
        if ($LASTEXITCODE -ne 0) {
            & git remote add origin $TargetRemote
        }
        else {
            & git remote set-url origin $TargetRemote
        }

        $PushOutput = & git push -u origin main 2>&1
        $PushExit = $LASTEXITCODE
        if ($PushExit -ne 0) {
            $PushText = $PushOutput | Out-String
            if ($PushText -match 'non-fast-forward|Updates were rejected|rejected.*fetch first') {
                Write-Host "远端已有更新的提交，脚本不会覆盖线上内容。" -ForegroundColor Yellow
                Write-Host "请确认拖入的是正确的项目文件夹；如果仍然失败，可以换一个 RepoName 重新部署。" -ForegroundColor Yellow
            }
            else {
                Write-Host "git push 失败。常见原因：网络不可用、GitHub 登录失效、或没有该仓库的推送权限。" -ForegroundColor Yellow
            }
            Write-Host "git push 输出："
            $PushOutput | ForEach-Object { Write-Host $_ }
            throw "git push failed (exit code $PushExit)"
        }
    }
    else {
        & git remote get-url origin *> $null
        if ($LASTEXITCODE -eq 0) {
            & git remote remove origin
        }
        & gh repo create "$GitHubTarget/$RepoName" --$Visibility --source $ProjectPath --remote origin --push
        if ($LASTEXITCODE -ne 0) { throw "gh repo create failed" }
    }
}
finally {
    Pop-Location
}

$ScopeArgs = @()
if ($VercelScope) {
    $ScopeArgs = @("--scope", $VercelScope)
}

Write-Step "Linking Vercel project"
Push-Location -LiteralPath $ProjectPath
try {
    $LinkOutput = & vercel link --yes --cwd $ProjectPath --non-interactive @ScopeArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "vercel link output:"
        $LinkOutput | ForEach-Object { Write-Host $_ }
        $LinkRetry = & vercel link --yes --project $VercelProjectName --cwd $ProjectPath --non-interactive @ScopeArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Host "vercel link retry output:"
            $LinkRetry | ForEach-Object { Write-Host $_ }
            throw "vercel link failed. Run 'vercel login' first, then run this script again."
        }
    }

    & vercel git connect "https://github.com/$GitHubTarget/$RepoName.git" --cwd $ProjectPath --non-interactive @ScopeArgs *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Note: automatic GitHub deployment was not connected, but this deployment still works." -ForegroundColor Yellow
    }

    Write-Step "Deploying to Vercel"
    $Output = & vercel deploy --prod --yes --project $VercelProjectName --json --cwd $ProjectPath --non-interactive @ScopeArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        $Output | ForEach-Object { Write-Host $_ }
        throw "vercel deploy failed"
    }

    $Text = $Output | Out-String
    $Url = $null

    $AliasedMatch = [regex]::Match($Text, 'Aliased\s+(https://[a-zA-Z0-9.-]+\.vercel\.app)')
    if ($AliasedMatch.Success) {
        $Url = $AliasedMatch.Groups[1].Value
    }

    if (-not $Url) {
        try {
            $Json = $Text | ConvertFrom-Json
            if ($Json -is [System.Array]) {
                foreach ($Item in $Json) {
                    if ($Item.url) { $Url = $Item.url; break }
                    if ($Item.alias) { $Url = $Item.alias; break }
                    if ($Item.aliases -is [System.Array] -and $Item.aliases.Count -gt 0) { $Url = $Item.aliases[0]; break }
                }
            }
            else {
                if ($Json.url) { $Url = $Json.url }
                if (-not $Url -and $Json.alias) { $Url = $Json.alias }
                if (-not $Url -and $Json.aliases -is [System.Array] -and $Json.aliases.Count -gt 0) { $Url = $Json.aliases[0] }
            }
        }
        catch { }
    }

    if (-not $Url) {
        $m = [regex]::Match($Text, 'https://[a-zA-Z0-9.-]+\.vercel\.app')
        if ($m.Success) { $Url = $m.Value }
    }
    if (-not $Url) {
        $m = [regex]::Match($Text, 'https://[a-zA-Z0-9.-]+\.vercel\.dev')
        if ($m.Success) { $Url = $m.Value }
    }
    if (-not $Url) { throw "Could not read the deployment URL from Vercel output." }
    if ($Url -notmatch '^https?://') { $Url = "https://$Url" }
}
finally {
    Pop-Location
}

Write-Host ""
Write-Host "Deployment finished! 部署完成！" -ForegroundColor Green
Write-Host "Public URL / 新网址: $Url" -ForegroundColor Green
try {
    Set-Clipboard -Value $Url
    Write-Host "The URL has been copied to your clipboard. 网址已复制到剪贴板。"
}
catch { }

if ($OpenBrowser) {
    Start-Process $Url
}
