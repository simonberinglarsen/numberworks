# Publish Numberworks to GitHub Pages (gh-pages branch).
#
#   .\publish.ps1                      # export web build, commit build/web to gh-pages, push
#   .\publish.ps1 -Message "Level 42 tweak"
#   .\publish.ps1 -Godot "C:\path\to\godot_console.exe"
#
# Live URL: https://simonberinglarsen.github.io/numberworks/
# Requires: Godot 4.8 (with Web export templates), git, push access to origin.

param(
    [string]$Godot = "",
    [string]$Message = ""
)

$ErrorActionPreference = "Stop"
$repo = $PSScriptRoot
$liveUrl = "https://simonberinglarsen.github.io/numberworks/"

function Fail([string]$msg) {
    Write-Host "publish: $msg" -ForegroundColor Red
    exit 1
}

# ---- locate Godot -----------------------------------------------------------
if (-not $Godot) {
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd) {
        $Godot = $cmd.Source
    } elseif (Test-Path "C:\Users\sends\AppData\Local\Programs\Godot\godot_console.exe") {
        $Godot = "C:\Users\sends\AppData\Local\Programs\Godot\godot_console.exe"
    } else {
        Fail "Godot not found - pass -Godot <path to godot_console.exe>"
    }
}
if (-not (Test-Path $Godot)) { Fail "Godot binary not found: $Godot" }

# ---- sanity: git repo + remote ---------------------------------------------
$remote = (& git -C $repo remote get-url origin 2>$null)
if (-not $remote) { Fail "no git 'origin' remote in $repo" }

# ---- 1) export the web build (fresh folder, so no stale files survive) ----
$web = Join-Path $repo "build\web"
if (Test-Path $web) { Remove-Item -Recurse -Force $web }
New-Item -ItemType Directory -Force -Path $web | Out-Null
Write-Host "publish: exporting web build with $Godot ..." -ForegroundColor Cyan
& $Godot --headless --path $repo --export-release "Web" (Join-Path $web "index.html") | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "web export failed (exit $LASTEXITCODE)" }
foreach ($f in @("index.html", "index.js", "index.wasm", "index.pck")) {
    if (-not (Test-Path (Join-Path $web $f))) { Fail "export is missing $f" }
}

# ---- 1b) copy PWA extras (manifest, icons, service worker with a fresh cache version) ----
$pwaSrc = Join-Path $repo "web"
$pwaFiles = @("manifest.webmanifest", "sw.js", "icon-192.png", "icon-512.png", "apple-touch-icon.png", "favicon.png")
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
foreach ($name in $pwaFiles) {
    $src = Join-Path $pwaSrc $name
    if (-not (Test-Path $src)) { Fail "web/$name not found" }
    if ($name -eq "sw.js") {
        $sw = (Get-Content $src -Raw).Replace("__BUILD__", $stamp).Replace("`r`n", "`n")
        [System.IO.File]::WriteAllText((Join-Path $web "sw.js"), $sw)
    } else {
        Copy-Item $src (Join-Path $web $name) -Force
    }
}

# ---- 1c) stamp the build id into index.html (shown in the menu footer + log) and version.txt ----
$indexPath = Join-Path $web "index.html"
$indexHtml = [System.IO.File]::ReadAllText($indexPath)
if ($indexHtml.Contains("__NW_BUILD__")) {
    $indexHtml = $indexHtml.Replace("__NW_BUILD__", $stamp)
} else {
    $indexHtml = $indexHtml.Replace("</head>", "<script>window.nwBuild = `"$stamp`";</script></head>")
}
[System.IO.File]::WriteAllText($indexPath, $indexHtml)
$gh = (& git -C $repo rev-parse --short HEAD 2>$null)
Set-Content -Path (Join-Path $web "version.txt") -Value "$stamp  main@$gh" -Encoding ASCII
Write-Host "publish: build id $stamp (main@$gh)" -ForegroundColor Cyan

$pck = Get-Item (Join-Path $web "index.pck")
Write-Host ("publish: export ok - index.pck {0:N0} KB" -f ($pck.Length / 1KB)) -ForegroundColor Cyan

# ---- 2) sync build/web into a temp checkout of gh-pages ---------------------
$pagesDir = Join-Path $env:TEMP "numberworks-gh-pages"
if (Test-Path (Join-Path $pagesDir ".git")) {
    & git -C $pagesDir fetch origin gh-pages | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "git fetch origin gh-pages failed" }
    & git -C $pagesDir reset --hard origin/gh-pages | Out-Null
    & git -C $pagesDir clean -fdx | Out-Null
} else {
    if (Test-Path $pagesDir) { Remove-Item -Recurse -Force $pagesDir }
    & git clone --quiet --branch gh-pages --single-branch $remote $pagesDir
    if ($LASTEXITCODE -ne 0) { Fail "could not clone gh-pages branch from $remote" }
}

# wipe everything except .git, copy the fresh export, keep .nojekyll
Get-ChildItem -Force $pagesDir | Where-Object { $_.Name -ne ".git" } | Remove-Item -Recurse -Force
Copy-Item (Join-Path $web "*") $pagesDir -Force -Recurse
New-Item -ItemType File -Path (Join-Path $pagesDir ".nojekyll") -Force | Out-Null

& git -C $pagesDir add -A | Out-Null
$status = (& git -C $pagesDir status --porcelain)
if (-not $status) {
    Write-Host "publish: gh-pages is already up to date - nothing to push." -ForegroundColor Yellow
    Write-Host "publish: live at $liveUrl"
    exit 0
}

if (-not $Message) {
    $Message = "Publish Numberworks web build (" + (Get-Date -Format "yyyy-MM-dd HH:mm") + ")"
}
& git -C $pagesDir -c user.name="Simon Larsen" -c user.email="sendsla@gmail.com" commit -m $Message | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "git commit failed" }
& git -C $pagesDir push origin gh-pages
if ($LASTEXITCODE -ne 0) { Fail "git push origin gh-pages failed" }

Write-Host "publish: done - GitHub Pages is rebuilding (usually 30-60 s)." -ForegroundColor Green
Write-Host "publish: live at $liveUrl" -ForegroundColor Green
Write-Host "publish: progress: gh api repos/simonberinglarsen/numberworks/pages/builds/latest --jq .status"
