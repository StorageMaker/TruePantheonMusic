@echo off
setlocal
chcp 65001 >nul
rem TruePantheonMusic one-click installer (self-contained: batch wrapper + embedded PowerShell).
rem Place next to TruePantheonMusic.dll (or at the root of the zip containing BepInEx\plugins\TruePantheonMusic),
rem extract the whole package first, then double-click this file.
setlocal EnableExtensions
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell"

set "TPM_SELF=%~f0"
set "TPM_BAT_DIR=%~dp0"
set "TPM_TMP=%TEMP%\tpm-install-%RANDOM%-%RANDOM%.ps1"

"%PS%" -NoProfile -ExecutionPolicy Bypass -Command "$raw=[IO.File]::ReadAllText($env:TPM_SELF,[Text.Encoding]::UTF8); $m='# ==== POWERSHELL_BODY ===='; $i=$raw.LastIndexOf($m); if($i -lt 0){exit 99}; [IO.File]::WriteAllText($env:TPM_TMP,$raw.Substring($i+$m.Length).TrimStart(),(New-Object Text.UTF8Encoding($true)))"
if errorlevel 1 goto extractfail

"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%TPM_TMP%" %*
set "TPM_RC=%ERRORLEVEL%"
del /f /q "%TPM_TMP%" >nul 2>&1
goto finish

:extractfail
echo.
echo [ERROR] Installer file is damaged or incomplete. Please extract the whole zip again and retry.
set "TPM_RC=99"

:finish
if exist "%TPM_TMP%" del /f /q "%TPM_TMP%" >nul 2>&1
echo %* | findstr /i /c:"-NoPause" >nul
if not errorlevel 1 goto exitcode
echo.
pause
:exitcode
endlocal & exit /b %TPM_RC%

# ==== POWERSHELL_BODY ====
param(
    [string]$GameDir,
    [string]$PackageDir,
    [string]$FromBatDir,
    [string]$SourceDir,
    [switch]$Uninstall,
    [switch]$KeepConfig,
    [switch]$NoDownload,
    [switch]$Yes,
    [switch]$NoPause
)

# ============================================================================
# 真正的万神殿音乐（TruePantheonMusic）一键安装 / 卸载脚本
# 设计参照「织忆圣所 The Loom of Recollection」官方 install.ps1：
#   1. 先检查、先下载，全部就绪并征得同意后才动游戏文件夹；游戏开着一律不装。
#   2. 模组整个文件夹原子替换：先复制到游戏所在盘的暂存区并逐文件核对 SHA-256，
#      再把旧文件夹整体挪到备份目录、新文件夹挪进去；中途失败自动换回旧目录。
#      旧版本残留的 .wav 等过期文件随旧目录一起进备份，不会混进新版本。
#   3. 不碰存档、不改 BepInEx 核心文件、不改游戏原文件。开关存档
#      BepInEx\config\TruePantheonMusic.json 保留不动。
# ============================================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

$ModName = '真正的万神殿音乐（TruePantheonMusic）'
$ExeName = 'Hollow Knight Silksong.exe'
$ProcName = 'Hollow Knight Silksong'
$SteamFolder = 'Hollow Knight Silksong'
$SteamAppId = '1030300'
$PluginFolderName = 'TruePantheonMusic'
$PluginDllName = 'TruePantheonMusic.dll'
$PluginAssembly = 'TruePantheonMusic'
$GodhomeAssembly = 'Godhome'
$GodhomeGuid = 'local.silksong.godhome'
$ManifestName = 'TruePantheonMusic.files.sha256'

# 没装 BepInEx 5 时自动下载的官方整合包（与织忆圣所安装器一致）。
$BepInExPack = @{
    Ns = 'silksong_modding'; Name = 'BepInExPack_Silksong'; Version = '1.0.3'
    Sha256 = 'a343275c6953ff12233e059d6d406fbdb9faf795fa695f12d5e7ad5c70fb6da7'
}

$RootDir = if ($env:TPM_BAT_DIR) { [IO.Path]::GetFullPath($env:TPM_BAT_DIR) } elseif ($FromBatDir) { [IO.Path]::GetFullPath($FromBatDir) } else { $PSScriptRoot }
$Work = Join-Path ([IO.Path]::GetTempPath()) ('tpm-work-' + [guid]::NewGuid().ToString('N'))
$Stamp = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0, 6)
$script:LockStream = $null
$script:LockPath = $null
$script:LogTemp = Join-Path ([IO.Path]::GetTempPath()) ('tpm-install-log-' + [guid]::NewGuid().ToString('N') + '.txt')
$script:Transcribing = $false
$game = $null
$exitCode = 0

function Write-Step([string]$text) { Write-Host ''; Write-Host ("== " + $text) -ForegroundColor Cyan }
function Write-Ok([string]$text) { Write-Host "  [OK] $text" -ForegroundColor Green }
function Write-Warn([string]$text) { Write-Host "  [!] $text" -ForegroundColor Yellow }
function Write-Info([string]$text) { Write-Host "  $text" }
function Stop-WithError([string]$msg) { throw $msg }

function Read-Answer([string]$prompt) {
    if ($Yes) { return $null }
    try { return Read-Host $prompt } catch { return $null }
}

# 默认“是”的确认；非交互（-Yes）或输入流关闭时按规则处理：默认项可用 allowYesDefault 控制。
function Ask-Yes([string]$question, [bool]$yesIsDefault = $true) {
    if ($Yes) { return $true }
    $suffix = if ($yesIsDefault) { '[Y/n]' } else { '[y/N]' }
    for ($i = 0; $i -lt 3; $i++) {
        $a = Read-Answer "$question $suffix"
        if ($null -eq $a) { return $yesIsDefault }
        $t = $a.Trim()
        if ($t -eq '') { return $yesIsDefault }
        if ($t -match '^[yY]') { return $true }
        if ($t -match '^[nN]') { return $false }
        Write-Warn '请输入 Y 或 N（或直接回车）。'
    }
    return $false
}

function Test-SamePath([string]$a, [string]$b) {
    if (-not $a -or -not $b) { return $false }
    return [IO.Path]::GetFullPath($a).TrimEnd('\') -ieq [IO.Path]::GetFullPath($b).TrimEnd('\')
}

function Test-UnderPath([string]$path, [string]$root) {
    if (-not $path -or -not $root) { return $false }
    $p = [IO.Path]::GetFullPath($path).TrimEnd('\')
    $r = [IO.Path]::GetFullPath($root).TrimEnd('\')
    return ($p -ieq $r) -or $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Get-RelPath([string]$gameRoot, [string]$fullPath) {
    $g = [IO.Path]::GetFullPath($gameRoot).TrimEnd('\')
    $p = [IO.Path]::GetFullPath($fullPath)
    if ($p.StartsWith($g + '\', [StringComparison]::OrdinalIgnoreCase)) { return $p.Substring($g.Length + 1) }
    return $p
}

# 杀毒软件扫描或资源管理器占用会让文件短暂锁住：重试几次。
function Invoke-WithRetry([scriptblock]$action, [int]$tries = 6) {
    for ($i = 1; ; $i++) {
        try { & $action; return } catch {
            if ($i -ge $tries) { throw }
            Start-Sleep -Milliseconds (300 * $i)
        }
    }
}

function Get-DirSha256([string]$file) {
    try { return (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() }
    catch { return $null }
}

function Get-DllVersionSafe([string]$path) {
    try {
        $an = [Reflection.AssemblyName]::GetAssemblyName($path)
        if ($an.Version) { return [string]$an.Version }
    } catch { }
    try {
        $v = (Get-Item -LiteralPath $path).VersionInfo.ProductVersion
        if ($v -and $v -match '^(\d+\.\d+\.\d+)') { return $Matches[1] }
    } catch { }
    return $null
}

# 判断某个 dll 文件是不是指定程序集名的 .NET 程序集（避免把别的 dll 误认成模组）。
function Test-IsAssembly([string]$path, [string]$assemblyName) {
    try {
        $an = [Reflection.AssemblyName]::GetAssemblyName($path)
        return ($an.Name -eq $assemblyName)
    } catch { return $false }
}

# ─────────────────────────── 安装包识别与预检 ───────────────────────────

# 支持两种摆放方式：
#   A. install.bat 和 TruePantheonMusic.dll 在同一目录（含 Music、music_config.json 等）；
#   B. install.bat 在压缩包根目录，模组在 BepInEx\plugins\TruePantheonMusic\ 下（与织忆圣所一致）。
# 用 .NET 原生 JavaScriptSerializer 校验纯 JSON 语法并读取 Tracks / PantheonOverrides。
# 不用 PowerShell 5.1 的 ConvertFrom-Json 做唯一裁判：它遇到空键名或仅大小写不同的重复键会直接抛异常，
# 而模组用的 Newtonsoft.Json 能正常读取。这里把“真正的语法错误”与“PS 键名限制”分开。
function Invoke-MusicConfigParse([string]$jsonText) {
    Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
    $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $ser.MaxJsonLength = 64 * 1024 * 1024
    $root = $ser.DeserializeObject($jsonText)   # 语法错误会在这里抛异常
    $files = New-Object System.Collections.Generic.List[string]
    $tracksCount = 0
    if ($root -is [System.Collections.IDictionary] -and $root.ContainsKey('Tracks') -and $root['Tracks'] -is [System.Collections.IDictionary]) {
        $tracks = $root['Tracks']
        $tracksCount = $tracks.Count
        foreach ($k in $tracks.Keys) {
            $t = $tracks[$k]
            if ($t -is [System.Collections.IDictionary]) {
                $fv = if ($t.ContainsKey('file') -and $t['file']) { [string]$t['file'] } else { '' }
                $files.Add($fv)
            }
        }
    }
    $ovCount = 0
    if ($root -is [System.Collections.IDictionary] -and $root.ContainsKey('PantheonOverrides') -and $root['PantheonOverrides'] -is [System.Collections.IDictionary]) {
        $ovCount = $root['PantheonOverrides'].Count
    }
    return @{ Root = $root; TrackCount = $tracksCount; TrackFiles = $files; OverridePantheons = $ovCount }
}

function Resolve-PackageSource {
    Write-Step '1. 识别当前目录中的模组文件'
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($SourceDir) { $candidates.Add([IO.Path]::GetFullPath($SourceDir)) }
    $candidates.Add($RootDir)
    $candidates.Add((Join-Path $RootDir 'BepInEx\plugins\TruePantheonMusic'))
    $candidates.Add((Join-Path $RootDir 'plugins\TruePantheonMusic'))
    $candidates.Add((Join-Path $RootDir 'TruePantheonMusic'))

    $found = $null
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c $PluginDllName) -PathType Leaf)) {
            if (Test-IsAssembly (Join-Path $c $PluginDllName) $PluginAssembly) { $found = $c; break }
        }
    }
    if (-not $found) {
        Stop-WithError @"
在当前目录没有找到模组本体文件 $PluginDllName（或者找到的 dll 已损坏、不是本模组）：
  当前目录：$RootDir

常见原因与处理：
  1) 直接在压缩软件（WinRAR / 7-Zip / 资源管理器压缩包视图）里双击了本批处理 —— 那样模组文件并没有被解压出来。
     请先把整个压缩包“解压到...”一个普通文件夹，再进文件夹双击 install.bat。
  2) install.bat 被单独挪走了。请把它放回 TruePantheonMusic.dll 所在目录（或 BepInEx 插件包根目录）再运行。
"@
    }

    $dllPath = Join-Path $found $PluginDllName
    $ver = Get-DllVersionSafe $dllPath
    Write-Ok "找到模组本体：$dllPath（版本 $(if ($ver) { $ver } else { '读不出，按文件哈希核对' })）"

    # 收集需要复制的文件：排除安装器自身的临时文件、日志、Office 锁文件等。
    $files = @{}
    $base = [IO.Path]::GetFullPath($found).TrimEnd('\')
    foreach ($f in Get-ChildItem -LiteralPath $found -Recurse -File -Force) {
        $rel = $f.FullName.Substring($base.Length + 1).Replace('\', '/')
        if ($rel -match '(^|/)(\.DS_Store|Thumbs\.db|desktop\.ini)$' -or $rel -match '~\$') { continue }
        if ($rel -match '\.(tmp|part|log)$') { continue }
        if ($rel -eq $ManifestName) { continue }
        $files[$rel] = $f.FullName
    }

    if (-not $files.Contains('music_config.json')) {
        Write-Warn '模组目录里没有 music_config.json：进游戏后会自动生成空白模板（不会播放专属曲）。建议把配好的 music_config.json 放在模组目录一起安装。'
    } else {
        # 预检 JSON 语法 + 引用的音频文件是否存在，把“配了曲但文件缺失”挡在安装前告知用户。
        try {
            $jsonText = [IO.File]::ReadAllText($files['music_config.json'], [Text.Encoding]::UTF8)
            $parsed = Invoke-MusicConfigParse $jsonText
        } catch {
            Stop-WithError "模组目录里的 music_config.json 不是合法的 JSON（$($_.Exception.Message)）。请检查是否漏了逗号、括号未闭合或文件被截断，修正后再运行。本次未改动任何文件。"
        }
        $missingAudio = New-Object System.Collections.Generic.List[string]
        $extOk = @('wav', 'mp3', 'ogg')
        $musicDir = Join-Path $found 'Music'
        $trackIdx = 0
        foreach ($fileVal in $parsed.TrackFiles) {
            $trackIdx++
            if ([string]::IsNullOrWhiteSpace($fileVal)) {
                continue
            }
            $ext = [IO.Path]::GetExtension($fileVal).TrimStart('.').ToLowerInvariant()
            if ($ext -and $extOk -notcontains $ext) {
                $missingAudio.Add("曲目文件 $fileVal 使用了不支持的格式（仅支持 wav/mp3/ogg）")
                continue
            }
            $p1 = Join-Path $musicDir $fileVal
            $p2 = Join-Path $found $fileVal
            if (-not (Test-Path -LiteralPath $p1 -PathType Leaf) -and -not (Test-Path -LiteralPath $p2 -PathType Leaf)) {
                $missingAudio.Add($fileVal)
            }
        }
        Write-Ok "配置预检通过：music_config.json 语法正确，曲库 $($parsed.TrackCount) 首，已配置殿 $($parsed.OverridePantheons) 个"
        if ($missingAudio.Count -gt 0) {
            Write-Warn "有 $($missingAudio.Count) 个配置引用的音频文件在 Music 目录里找不到，游戏内这些曲目会回退为原版音乐："
            foreach ($m in ($missingAudio | Select-Object -First 8)) { Write-Info "    - $m" }
            if ($missingAudio.Count -gt 8) { Write-Info "    ... 其余 $($missingAudio.Count - 8) 项略" }
            if (-not (Ask-Yes '仍然继续安装（缺失的曲目进游戏后走原版音乐回退）？' $false)) {
                Stop-WithError '已取消安装（音频文件不齐）。请把对应音频文件放进 Music 目录后再运行；本次未改动任何文件。'
            }
        } else {
            $musicFiles = @(Get-ChildItem -LiteralPath $musicDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.mp3', '.wav', '.ogg') })
            if ($musicFiles.Count -gt 0) {
                $mb = [math]::Round((($musicFiles | Measure-Object Length -Sum).Sum) / 1MB, 1)
                Write-Ok "音频检查通过：Music 目录共 $($musicFiles.Count) 个音频文件（约 $mb MB），配置引用全部存在"
            } else {
                Write-Warn 'Music 目录里没有任何 mp3/wav/ogg 文件。'
            }
        }
    }

    # 统计 SHA-256，用于暂存核对与安装后核对。
    $hashes = @{}
    foreach ($rel in $files.Keys) {
        $h = Get-DirSha256 $files[$rel]
        if (-not $h) { Stop-WithError "无法读取模组文件（可能被占用）：$($files[$rel])。请关闭正在占用它的程序后重试。" }
        $hashes[$rel] = $h
    }
    return @{ Dir = $found; Files = $files; Hashes = $hashes; Version = $ver }
}

# ─────────────────────────── 游戏路径查找 ───────────────────────────

function Test-GameDir([string]$dir) {
    if (-not $dir) { return $false }
    try { return [IO.File]::Exists([IO.Path]::Combine($dir, $ExeName)) } catch { return $false }
}

function Get-SteamLibraries {
    $roots = @()
    foreach ($key in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try {
            $p = Get-ItemProperty -Path $key -ErrorAction Stop
            foreach ($v in $p.SteamPath, $p.InstallPath) { if ($v) { $roots += ($v -replace '/', '\') } }
        } catch { }
    }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
            foreach ($sub in 'SteamLibrary', 'Steam', 'Program Files (x86)\Steam', 'Program Files\Steam', 'Games\Steam', 'Games\SteamLibrary') {
                $roots += [IO.Path]::Combine($d.RootDirectory.FullName, $sub)
            }
        } catch { }
    }
    $libs = @()
    foreach ($r in $roots | Select-Object -Unique) {
        try {
            if (-not [IO.Directory]::Exists([IO.Path]::Combine($r, 'steamapps'))) { continue }
            $libs += $r
            $vdf = [IO.Path]::Combine($r, 'steamapps\libraryfolders.vdf')
            if ([IO.File]::Exists($vdf)) {
                $vdfText = [IO.File]::ReadAllText($vdf)
                foreach ($m in [regex]::Matches($vdfText, '"(?:path|\d+)"\s+"([^"]+)"')) {
                    $val = $m.Groups[1].Value.Replace('\\', '\')
                    if ($val -match '^[A-Za-z]:\\' -and [IO.Directory]::Exists([IO.Path]::Combine($val, 'steamapps'))) { $libs += $val }
                }
            }
        } catch { }
    }
    $seen = @{}
    $out = @()
    foreach ($l in $libs) {
        try { $k = [IO.Path]::GetFullPath($l).TrimEnd('\').ToLowerInvariant() } catch { continue }
        if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $out += $l }
    }
    return $out
}

function Get-SteamManifest([string]$gamePath) {
    try {
        $steamapps = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($gamePath.TrimEnd('\')))
        $acf = [IO.Path]::Combine($steamapps, "appmanifest_$SteamAppId.acf")
        if (-not [IO.File]::Exists($acf)) { return $null }
        $t = [IO.File]::ReadAllText($acf)
        $dir = [regex]::Match($t, '"installdir"\s+"([^"]+)"').Groups[1].Value
        if ($dir -and -not ([IO.Path]::GetFileName($gamePath.TrimEnd('\')) -ieq $dir)) { return $null }
        return @{ BuildId = [regex]::Match($t, '"buildid"\s+"(\d+)"').Groups[1].Value }
    } catch { return $null }
}

function Get-GameCandidates {
    $list = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    $add = {
        param([string]$dir)
        if (-not (Test-GameDir $dir)) { return }
        $full = [IO.Path]::GetFullPath($dir).TrimEnd('\')
        $k = $full.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { return }
        $seen[$k] = $true
        $list.Add($full)
    }
    foreach ($lib in Get-SteamLibraries) {
        try {
            $steamapps = [IO.Path]::Combine($lib, 'steamapps')
            $acf = [IO.Path]::Combine($steamapps, "appmanifest_$SteamAppId.acf")
            if ([IO.File]::Exists($acf)) {
                $dir = [regex]::Match([IO.File]::ReadAllText($acf), '"installdir"\s+"([^"]+)"').Groups[1].Value
                if ($dir) { & $add ([IO.Path]::Combine($steamapps, "common\$dir")) }
            }
            & $add ([IO.Path]::Combine($steamapps, "common\$SteamFolder"))
        } catch { }
    }
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
            foreach ($sub in 'GOG Galaxy\Games\Hollow Knight Silksong', 'Program Files (x86)\GOG Galaxy\Games\Hollow Knight Silksong',
                'Program Files\GOG Galaxy\Games\Hollow Knight Silksong', 'Games\Hollow Knight Silksong') {
                & $add ([IO.Path]::Combine($d.RootDirectory.FullName, $sub))
            }
        } catch { }
    }
    return @($list | Sort-Object { if (Get-SteamManifest $_) { 0 } else { 1 } })
}

function Read-GameDir {
    Write-Info '请把游戏文件夹路径粘贴到下面（Steam 库中右键游戏 → 管理 → 浏览本地文件，复制地址栏路径）：'
    for ($i = 0; $i -lt 3; $i++) {
        $a = Read-Answer '游戏文件夹路径'
        if ($null -eq $a) { break }
        $g = $a.Trim().Trim('"')
        try { if ([IO.File]::Exists($g) -and [IO.Path]::GetFileName($g) -ieq $ExeName) { $g = [IO.Path]::GetDirectoryName($g) } } catch { }
        if (Test-GameDir $g) { return [IO.Path]::GetFullPath($g).TrimEnd('\') }
        Write-Warn "该路径下没有找到 $ExeName，请重新输入。"
    }
    Stop-WithError '连续 3 次输入的路径都不是游戏根目录，未做任何修改。'
}

function Describe-Game([string]$gamePath) {
    $parts = @()
    $parts += $(if (Get-SteamManifest $gamePath) { 'Steam 登记' } else { '非 Steam 登记路径' })
    $parts += $(if (Test-Path -LiteralPath (Join-Path $gamePath 'BepInEx\core\BepInEx.dll')) { '有 BepInEx' } else { '无 BepInEx' })
    $parts += $(if (Test-Path -LiteralPath (Join-Path $gamePath 'BepInEx\plugins\Godhome\Godhome.dll')) { '有织忆圣所' } else { '无织忆圣所' })
    $parts += $(if (Test-Path -LiteralPath (Join-Path $gamePath "BepInEx\plugins\$PluginFolderName\$PluginDllName")) { '已装本模组' } else { '未装本模组' })
    return $parts -join '，'
}

function Find-Game {
    Write-Step '2. 查找《空洞骑士：丝之歌》游戏目录'
    if ($GameDir) {
        $g = $GameDir.Trim().Trim('"')
        try { if ([IO.File]::Exists($g) -and [IO.Path]::GetFileName($g) -ieq $ExeName) { $g = [IO.Path]::GetDirectoryName($g) } } catch { }
        if (Test-GameDir $g) { $script:gameFound = [IO.Path]::GetFullPath($g).TrimEnd('\') }
        else { Stop-WithError "-GameDir 指定的路径下没有 $ExeName：$g" }
        Write-Ok "使用指定游戏目录：$script:gameFound"
        return $script:gameFound
    }
    # 如果安装器本身就在某份游戏的目录树下（例如已经在 BepInEx\plugins\TruePantheonMusic 里），优先认这份游戏。
    $d = $RootDir
    while ($d) {
        if (Test-GameDir $d) {
            $script:gameFound = [IO.Path]::GetFullPath($d).TrimEnd('\')
            Write-Ok "安装器位于游戏目录内，自动识别该游戏：$script:gameFound"
            return $script:gameFound
        }
        $parent = [IO.Path]::GetDirectoryName($d)
        if (-not $parent -or $parent -eq $d) { break }
        $d = $parent
    }
    $cands = @(Get-GameCandidates)
    if ($cands.Count -eq 1) {
        Write-Ok "自动找到游戏目录：$($cands[0])"
        return $cands[0]
    }
    if ($cands.Count -eq 0) {
        if ($Yes) { Stop-WithError "自动查找未找到游戏目录（Hollow Knight Silksong.exe），且处于 -Yes 非交互模式。请用 -GameDir `"游戏路径`" 指定。" }
        Write-Warn '未能自动找到游戏目录。'
        $script:gameFound = Read-GameDir
        return $script:gameFound
    }
    Write-Info '找到多份游戏目录，请选择要安装到哪一份：'
    for ($i = 0; $i -lt $cands.Count; $i++) {
        Write-Host ("  {0}. {1}（{2}）" -f ($i + 1), $cands[$i], (Describe-Game $cands[$i]))
    }
    if ($Yes) { Stop-WithError '找到多份游戏目录，非交互模式无法确定装哪一份，请用 -GameDir 指定。' }
    for ($t = 0; $t -lt 3; $t++) {
        $a = Read-Answer '输入编号（直接回车 = 1，输入 0 手动粘贴路径）'
        if ($null -eq $a -or $a.Trim() -eq '') { return $cands[0] }
        $a = $a.Trim()
        if ($a -eq '0') { return (Read-GameDir) }
        $n = 0
        if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $cands.Count) { return $cands[$n - 1] }
        Write-Warn '没有这个编号，请重新输入。'
    }
    Stop-WithError '未选择游戏目录，取消安装。'
}

# ─────────────────────────── 环境、权限与依赖检查 ───────────────────────────

function Test-TargetGameRunning([string]$gameRoot) {
    # 只拦截正在运行“本次目标目录下那份游戏”的进程（按 exe 完整路径比对，读不到路径时保守拦截）。
    # 这样电脑上另一份不同目录的游戏副本开着，不会误伤本次安装；也绝不按进程名去杀任何进程。
    $procs = @(Get-Process -Name $ProcName -ErrorAction SilentlyContinue)
    $targetExe = Join-Path $gameRoot $ExeName
    foreach ($p in $procs) {
        try {
            if (-not $p.Path) { return $true }
            if (Test-SamePath $p.Path $targetExe) { return $true }
        } catch { return $true }
    }
    return $false
}

function Assert-GameNotRunning([string]$gameRoot) {
    if (Test-TargetGameRunning $gameRoot) {
        Stop-WithError @"
目标游戏《空洞骑士：丝之歌》当前正在运行（$gameRoot）！
安装/更新插件时 DLL 与音频文件可能被锁定，且游戏只在启动时加载插件。
请先完全退出游戏（回到桌面，而不是只退回主菜单），再重新双击 install.bat。
本次未改动任何文件。
"@
    }
    Write-Ok '目标游戏目录的进程未运行，可以安全写入模组文件'
}

function Assert-Writable([string]$gameRoot) {
    $dir = Join-Path $gameRoot 'BepInEx'
    if (-not (Test-Path -LiteralPath $dir)) { $dir = $gameRoot }
    $t = Join-Path $dir ('.tpm-write-test-' + [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($t, 'ok')
        Remove-Item -LiteralPath $t -Force -ErrorAction SilentlyContinue
    } catch {
        Stop-WithError @"
没有写入游戏目录的权限（$($_.Exception.Message)）。
常见原因：游戏装在 Program Files 受保护目录、或被 Windows 安全中心的“受控文件夹访问”拦截。
处理方法：右键 install.bat →“以管理员身份运行”再试一次。
本次未改动任何文件。
"@
    }
    Write-Ok '游戏目录写入权限正常'
}

function Enter-InstallLock([string]$gameRoot) {
    $dir = Join-Path $gameRoot 'BepInEx'
    New-Item -ItemType Directory -Force $dir | Out-Null
    $script:LockPath = Join-Path $dir 'TruePantheonMusic-install.lock'
    try {
        $script:LockStream = [IO.File]::Open($script:LockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    } catch {
        $script:LockPath = $null
        Stop-WithError '检测到另一个本模组的安装/卸载窗口正在操作这份游戏。请关闭其他安装窗口后再运行。'
    }
}

function Exit-InstallLock {
    if ($script:LockStream) {
        try { $script:LockStream.Dispose() } catch { }
        $script:LockStream = $null
        if ($script:LockPath) { Remove-Item -LiteralPath $script:LockPath -Force -ErrorAction SilentlyContinue }
    }
}

function Test-Doorstop([string]$gameRoot, [switch]$FixIfAsked) {
    $cfg = Join-Path $gameRoot 'doorstop_config.ini'
    if (-not (Test-Path -LiteralPath $cfg -PathType Leaf)) {
        Write-Warn "游戏根目录缺少 doorstop_config.ini，BepInEx 可能不会随游戏启动：$cfg"
        return $false
    }
    $text = [IO.File]::ReadAllText($cfg, [Text.Encoding]::UTF8)
    $ok = $true
    if ($text -match '(?im)^\s*enabled\s*=\s*false\b') {
        $ok = $false
        if ($FixIfAsked -and (Ask-Yes 'doorstop_config.ini 中 enabled = false（BepInEx 被禁用）。是否帮你改成 enabled = true？' $true)) {
            try {
                $fixed = [regex]::Replace($text, '(?im)^(\s*enabled\s*=\s*)false\b', '${1}true')
                [IO.File]::WriteAllText($cfg, $fixed, (New-Object Text.UTF8Encoding($false)))
                Write-Ok '已把 doorstop_config.ini 的 enabled 改为 true'
                $ok = $true
            } catch { Write-Warn "修改 doorstop_config.ini 失败：$($_.Exception.Message)，请手动改为 enabled = true" }
        } else {
            Write-Warn "doorstop_config.ini 中 enabled = false，BepInEx 不会加载！请手动改为 enabled = true（$cfg）"
        }
    }
    if ($text -notmatch '(?i)BepInEx\.Preloader\.dll') {
        Write-Warn 'doorstop_config.ini 的 target_assembly 未指向 BepInEx.Preloader.dll，请检查是否与其他模组加载器冲突。'
    }
    return $ok
}

# 已装 BepInEx 5 返回 $true；BepInEx 6 直接报错停止。
function Test-BepInEx5([string]$gameRoot) {
    $core = Join-Path $gameRoot 'BepInEx\core\BepInEx.dll'
    $core6 = Join-Path $gameRoot 'BepInEx\core\BepInEx.Core.dll'
    $loader = Join-Path $gameRoot 'winhttp.dll'
    if (Test-Path -LiteralPath $core6) {
        Stop-WithError '检测到游戏安装的是 BepInEx 6（BepInEx.Core.dll）。本模组与织忆圣所都要求 BepInEx 5（BepInEx.dll），请先清理/更换为 BepInEx 5（可用 Thunderstore 的 BepInExPack_Silksong）。'
    }
    if ((Test-Path -LiteralPath $core -PathType Leaf) -and (Test-Path -LiteralPath $loader -PathType Leaf)) {
        $v = (Get-Item -LiteralPath $core).VersionInfo.FileVersion
        if ($v -and -not $v.StartsWith('5.')) {
            Stop-WithError "游戏目录里的 BepInEx 版本是 $v，不是本模组要求的 BepInEx 5。"
        }
        return $true
    }
    return $false
}

function Find-BepInEx5PackageZip {
    $file = "$($BepInExPack.Ns)-$($BepInExPack.Name)-$($BepInExPack.Version).zip"
    foreach ($dir in @($PackageDir, $RootDir, (Join-Path $RootDir 'deps')) | Where-Object { $_ }) {
        try { $p = [IO.Path]::Combine($dir, $file) } catch { continue }
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            $actual = (Get-DirSha256 $p)
            if ($actual -ne $BepInExPack.Sha256) {
                Stop-WithError "本地的 BepInEx 包 SHA-256 校验失败（文件损坏或被改过）：$p`n期望 $BepInExPack.Sha256`n实际 $actual`n请删除该文件后重试，或去 Thunderstore 重新下载。"
            }
            Write-Ok "使用本地已下载的 BepInEx 包（SHA-256 校验通过）：$p"
            return $p
        }
    }
    $url = "https://thunderstore.io/package/download/$($BepInExPack.Ns)/$($BepInExPack.Name)/$($BepInExPack.Version)/"
    if ($NoDownload) {
        Stop-WithError "游戏未安装 BepInEx 5，且指定了 -NoDownload 不允许联网。请手动下载 $url 后重新运行（去掉 -NoDownload 可自动下载安装）。"
    }
    Write-Info "未检测到 BepInEx 5，准备从 Thunderstore 下载 BepInExPack_Silksong $($BepInExPack.Version)："
    Write-Info $url
    New-Item -ItemType Directory -Force $Work | Out-Null
    $out = Join-Path $Work $file
    $part = "$out.part"
    $lastErr = $null
    for ($try = 1; $try -le 3; $try++) {
        try {
            if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue }
            Invoke-WebRequest -Uri $url -OutFile $part -UseBasicParsing -TimeoutSec 600
            $actual = Get-DirSha256 $part
            if ($actual -ne $BepInExPack.Sha256) { throw "SHA-256 不匹配（期望 $($BepInExPack.Sha256)，实际 $actual）" }
            Move-Item -LiteralPath $part -Destination $out -Force
            $lastErr = $null
            break
        } catch {
            $lastErr = $_.Exception.Message
            if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue }
            Write-Warn "第 $try 次下载失败：$lastErr"
            if ($try -lt 3) { Start-Sleep -Seconds (2 * $try) }
        }
    }
    if ($lastErr) {
        Stop-WithError @"
下载 BepInExPack_Silksong 失败：$lastErr
你可以用浏览器手动下载这个官方包：
  $url
把下载到的 zip（不要解压）放到 install.bat 同一目录（或 deps 子目录）后，再重新双击 install.bat。
"@
    }
    return $out
}

function Expand-BepInExPack([string]$zip) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $dir = Join-Path $Work ('bep-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force $dir | Out-Null
    $za = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $root = [IO.Path]::GetFullPath($dir + '\')
        foreach ($e in $za.Entries) {
            $dst = [IO.Path]::GetFullPath((Join-Path $dir ($e.FullName -replace '/', '\')))
            if (-not $dst.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { Stop-WithError "BepInEx 压缩包包含非法路径：$($e.FullName)" }
            if ($e.FullName.EndsWith('/') -or $e.FullName.EndsWith('\')) { New-Item -ItemType Directory -Force $dst | Out-Null; continue }
            New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dst, $true)
        }
    } finally { $za.Dispose() }
    $src = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'winhttp.dll' -File -ErrorAction SilentlyContinue |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.DirectoryName 'BepInEx') } |
        Select-Object -First 1
    if (-not $src) { Stop-WithError '下载的 BepInExPack 压缩包结构异常（找不到 winhttp.dll 与 BepInEx 目录），未安装。' }
    return $src.DirectoryName
}

function Install-BepInExIfNeeded([string]$gameRoot, [bool]$bepAlreadyOk, [string]$zipPath) {
    if ($bepAlreadyOk) {
        $v = (Get-Item -LiteralPath (Join-Path $gameRoot 'BepInEx\core\BepInEx.dll')).VersionInfo.FileVersion
        Write-Ok "BepInEx 5 已安装$(if ($v) { "（$v）" })，无需重复安装"
        Test-Doorstop $gameRoot -FixIfAsked | Out-Null
        return
    }
    $srcDir = Expand-BepInExPack $zipPath
    Write-Info '正在把 BepInExPack_Silksong 安装到游戏目录（只补充缺失文件，不覆盖已有文件）...'
    foreach ($f in Get-ChildItem -LiteralPath $srcDir -Recurse -File -Force) {
        $rel = $f.FullName.Substring($srcDir.Length).TrimStart('\')
        $dst = Join-Path $gameRoot $rel
        if (Test-Path -LiteralPath $dst) { continue }
        New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
        Invoke-WithRetry { Copy-Item -LiteralPath $f.FullName -Destination $dst -Force }
    }
    if (-not (Test-BepInEx5 $gameRoot)) { Stop-WithError 'BepInEx 5 安装失败：BepInEx\core\BepInEx.dll 不存在。' }
    Test-Doorstop $gameRoot -FixIfAsked | Out-Null
    Write-Ok "BepInExPack_Silksong $($BepInExPack.Version) 安装完成（首次启动游戏加载会慢一些，属正常现象）"
}

# 依赖与环境汇总检查（在动游戏目录前做完）。
function Test-Environment([string]$gameRoot) {
    Write-Step '3. 检查运行环境与依赖（BepInEx 5 / HarmonyX / 织忆圣所）'
    $bepOk = Test-BepInEx5 $gameRoot
    if ($bepOk) { Write-Ok 'BepInEx 5 环境检查通过' } else { Write-Warn '未检测到 BepInEx 5（将自动安装官方 BepInExPack_Silksong）' }

    $doorstopOk = Test-Doorstop $gameRoot -FixIfAsked
    $bepZip = $null
    if (-not $bepOk) {
        # 先下载好，游戏目录此时还完全没动。
        $bepZip = Find-BepInEx5PackageZip
    }

    # HarmonyX：BepInEx 5 自带（0Harmony.dll / 0Harmony20.dll），只检查不覆盖。
    $harmony1 = Join-Path $gameRoot 'BepInEx\core\0Harmony.dll'
    $harmony2 = Join-Path $gameRoot 'BepInEx\core\0Harmony20.dll'
    if ($bepOk) {
        if ((Test-Path -LiteralPath $harmony1) -or (Test-Path -LiteralPath $harmony2)) {
            Write-Ok 'HarmonyX（0Harmony.dll）依赖已就绪（BepInEx 5 自带）'
        } else {
            Stop-WithError "BepInEx 目录存在但缺少 HarmonyX（BepInEx\core\0Harmony.dll）。本模组使用 Harmony 补丁，缺它无法运行。请修复/重装 BepInEx 5 后再试。"
        }
    } else {
        Write-Info 'HarmonyX 检查：将随 BepInExPack_Silksong 一并提供。'
    }

    # 织忆圣所（软依赖，但本模组就是为织忆圣所做的，缺了要明确告知）。
    $pluginsDir = Join-Path $gameRoot 'BepInEx\plugins'
    $godhomeDll = Join-Path $pluginsDir 'Godhome\Godhome.dll'
    $godhomeVer = $null
    $godhomePresent = $false
    if (Test-Path -LiteralPath $godhomeDll -PathType Leaf) {
        $godhomeVer = Get-DllVersionSafe $godhomeDll
        $godhomePresent = $true
    } elseif (Test-Path -LiteralPath $pluginsDir) {
        foreach ($f in Get-ChildItem -LiteralPath $pluginsDir -Recurse -Filter '*.dll' -File -ErrorAction SilentlyContinue) {
            if (Test-IsAssembly $f.FullName $GodhomeAssembly) { $godhomePresent = $true; $godhomeVer = Get-DllVersionSafe $f.FullName; break }
        }
    }
    if ($godhomePresent) {
        Write-Ok "织忆圣所（Godhome）已安装$(if ($godhomeVer) { "，版本 $godhomeVer" })"
    } else {
        Write-Warn '未检测到织忆圣所（Godhome）！本模组是织忆圣所的附属音乐插件，单独安装不会触发万神殿专属换曲。'
        if (-not (Ask-Yes '确定要在未安装织忆圣所的情况下仍继续安装本模组吗？' $false)) {
            Stop-WithError '已取消安装。请先安装织忆圣所（The Loom of Recollection）后再运行本安装程序；本次未改动模组文件。'
        }
    }

    # 游戏自带程序集（Newtonsoft.Json 用于读配置、PlayMaker.dll 用于读 Boss FSM）。
    $managed = Join-Path $gameRoot 'Hollow Knight Silksong_Data\Managed'
    foreach ($needDll in 'Newtonsoft.Json.dll', 'PlayMaker.dll') {
        if (Test-Path -LiteralPath (Join-Path $managed $needDll)) { Write-Ok "游戏自带依赖 $needDll 正常" }
        else { Write-Warn "游戏目录 Managed 下没找到 $needDll（路径异常或游戏文件不完整）。" }
    }

    # Vortex / r2modman / Gale 等模组管理器提示：它们托管的副本不在本次安装范围内。
    $mgrFound = New-Object System.Collections.Generic.List[string]
    foreach ($pat in @(
        (Join-Path $env:APPDATA 'r2modmanPlus-local\*\profiles\*\BepInEx\plugins'),
        (Join-Path $env:APPDATA 'Thunderstore Mod Manager\DataFolder\*\profiles\*\BepInEx\plugins'),
        (Join-Path $env:APPDATA 'com.kesomannen.gale\*\profiles\*\BepInEx\plugins'),
        (Join-Path $env:APPDATA 'Vortex\hollowknightsilksong\mods')
    )) {
        foreach ($p in @(Get-Item -Path $pat -ErrorAction SilentlyContinue)) {
            foreach ($d in @(Get-ChildItem -LiteralPath $p.FullName -Recurse -Filter $PluginDllName -File -ErrorAction SilentlyContinue)) {
                if ($d.DirectoryName -notlike '*__vortex_staging_folder*' -and $d.DirectoryName -notlike '*Vortex*mods*TruePantheonMusic*' -and $pat -notlike '*Vortex*') {
                    $mgrFound.Add($d.FullName)
                } elseif ($pat -like '*Vortex*') {
                    $mgrFound.Add($d.FullName)
                }
            }
        }
    }
    foreach ($m in ($mgrFound | Select-Object -Unique)) {
        Write-Warn "模组管理器的配置目录里也有一份本模组：$m（本安装器只更新游戏目录里的副本；若你从模组管理器启动游戏，请注意以哪份为准）。"
    }

    return @{ BepInExOk = $bepOk; BepZip = $bepZip; GodhomePresent = $godhomePresent }
}

# ─────────────────────────── 备份、原子替换与重复副本 ───────────────────────────

# 把整个目录 $new 换到 $dst：旧的先挪到 $old，新的挪进去，失败自动把旧目录挪回原位。
function Switch-DirectoryAtomic([string]$new, [string]$dst, [string]$old, [string]$label) {
    New-Item -ItemType Directory -Force (Split-Path $dst -Parent) | Out-Null
    $hadOld = Test-Path -LiteralPath $dst
    if ($hadOld) {
        try { Invoke-WithRetry { [IO.Directory]::Move($dst, $old) } }
        catch {
            Stop-WithError @"
无法移走旧的 $label 目录：$dst
原因：$($_.Exception.Message)
通常是旧目录里的文件被占用：游戏正在运行、资源管理器打开着该目录或在预览里面的音频，或杀毒软件正在扫描。
处理方法：关闭游戏、关掉打开了该目录的资源管理器窗口/预览窗格，稍等几秒后重新运行 install.bat。本次未替换模组。
"@
        }
    }
    try { Invoke-WithRetry { [IO.Directory]::Move($new, $dst) } }
    catch {
        $msg = $_.Exception.Message
        if ($hadOld) {
            try { Invoke-WithRetry { [IO.Directory]::Move($old, $dst) } }
            catch {
                Stop-WithError "新目录移入失败（$msg），且旧目录自动回滚也失败！旧版本完整保存在 $old ，请手动把它移回 $dst 。"
            }
        }
        Stop-WithError "新版本移入游戏目录失败（$msg），已自动恢复原目录。可尝试以管理员身份运行。"
    }
    return $hadOld
}

function Write-ManifestFile([string]$dir, $hashes) {
    $lines = @()
    foreach ($k in ($hashes.Keys | Sort-Object)) {
        $lines += "$($hashes[$k])  $k"
    }
    [IO.File]::WriteAllLines((Join-Path $dir $ManifestName), $lines, (New-Object Text.UTF8Encoding($false)))
}

function Install-TruePantheonMusic([string]$gameRoot, $pkg, $envState) {
    Write-Step '4. 安装模组文件（暂存核对 → 原子替换，旧版本自动备份）'
    $pluginsDir = Join-Path $gameRoot 'BepInEx\plugins'
    $dst = Join-Path $pluginsDir $PluginFolderName
    New-Item -ItemType Directory -Force $pluginsDir | Out-Null

    # 若游戏内已有一份不同的 music_config.json，询问保留哪份（旧目录无论如何都会进备份，不会丢）。
    $existingCfg = Join-Path $dst 'music_config.json'
    $pkgCfg = Join-Path $pkg.Dir 'music_config.json'
    $useExistingCfg = $false
    if ((Test-Path -LiteralPath $existingCfg -PathType Leaf) -and (Test-Path -LiteralPath $pkgCfg -PathType Leaf)) {
        $hOld = Get-DirSha256 $existingCfg
        $hNew = Get-DirSha256 $pkgCfg
        if ($hOld -and $hNew -and $hOld -ne $hNew) {
            if ($KeepConfig) {
                $useExistingCfg = $true
            } elseif (-not $Yes) {
                $useExistingCfg = -not (Ask-Yes '游戏内现有的 music_config.json 与安装包里的不同。使用安装包内的配置覆盖吗？（选 N 保留你游戏内现有的配置）' $true)
            }
        }
    }

    $backup = Join-Path $gameRoot "BepInEx\TruePantheonMusic-backup\$Stamp"
    $staging = Join-Path $backup 'new-TruePantheonMusic'
    $oldBackup = Join-Path $backup 'old-TruePantheonMusic'
    New-Item -ItemType Directory -Force $staging | Out-Null

    try {
        foreach ($rel in $pkg.Files.Keys) {
            $from = $pkg.Files[$rel]
            $to = Join-Path $staging ($rel -replace '/', '\')
            New-Item -ItemType Directory -Force (Split-Path $to -Parent) | Out-Null
            Invoke-WithRetry { Copy-Item -LiteralPath $from -Destination $to -Force }
        }
        if ($useExistingCfg) {
            Invoke-WithRetry { Copy-Item -LiteralPath $existingCfg -Destination (Join-Path $staging 'music_config.json') -Force }
            Write-Info '按你的选择保留了游戏内原有的 music_config.json（仅更新程序与音频文件）。'
        }

        # 逐文件核对暂存区 SHA-256（防磁盘满/杀毒软件拦截造成半残目录）。
        $bad = @()
        foreach ($rel in $pkg.Hashes.Keys) {
            $checkRel = $rel
            if ($useExistingCfg -and $rel -eq 'music_config.json') { continue }
            $p = Join-Path $staging ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $p -PathType Leaf) -or (Get-DirSha256 $p) -ne $pkg.Hashes[$rel]) {
                $bad += $rel
            }
        }
        if ($bad.Count -gt 0) {
            Stop-WithError "复制到暂存区后文件校验不一致（$($bad -join '、')）。可能是磁盘空间不足或杀毒软件拦截。游戏内原有版本未被改动。"
        }
        $expectedCfgHash = if ($useExistingCfg) { Get-DirSha256 $existingCfg } else { $pkg.Hashes['music_config.json'] }
        if ($pkg.Hashes.Contains('music_config.json')) {
            if ((Get-DirSha256 (Join-Path $staging 'music_config.json')) -ne $expectedCfgHash) {
                Stop-WithError '暂存区 music_config.json 校验失败，未替换旧版本。'
            }
        }
        Write-ManifestFile $staging $pkg.Hashes
        Write-Ok "暂存区核对完成：共 $($pkg.Files.Count) 个模组文件 SHA-256 一致"

        $hadOld = Switch-DirectoryAtomic $staging $dst $oldBackup $PluginFolderName
        if ($hadOld) {
            Write-Ok "旧版本已完整移入备份（未删除，避免丢失你的自定义音频或配置）：$oldBackup"
        }

        # 处理散落在别处的重复 TruePantheonMusic.dll（BepInEx 会把它们也加载一遍，导致重复打补丁/冲突）。
        $dupes = @()
        foreach ($f in Get-ChildItem -LiteralPath $pluginsDir -Recurse -Filter '*.dll' -File -Force -ErrorAction SilentlyContinue) {
            if (Test-UnderPath $f.FullName $dst) { continue }
            if ($f.Name -ieq $PluginDllName -or (Test-IsAssembly $f.FullName $PluginAssembly)) { $dupes += $f.FullName }
        }
        if ($dupes.Count -gt 0) {
            Write-Warn "在 BepInEx\plugins 其他位置发现了本模组的重复副本（会让 BepInEx 重复加载插件）："
            foreach ($d in $dupes) { Write-Info "    - $d" }
            if (Ask-Yes '把以上重复副本挪到备份文件夹（不直接删除）吗？' $true) {
                foreach ($d in $dupes) {
                    try {
                        $relD = Get-RelPath $gameRoot $d
                        $toD = Join-Path $backup ("duplicate-" + $relD -replace '[:\\]', '_')
                        New-Item -ItemType Directory -Force (Split-Path $toD -Parent) | Out-Null
                        # 若文件名被替换成下划线，直接放进 dup 目录保持原名
                        $dupDir = Join-Path $backup 'duplicates'
                        New-Item -ItemType Directory -Force $dupDir | Out-Null
                        $idx = 0
                        $destFile = Join-Path $dupDir ([IO.Path]::GetFileName($d))
                        while (Test-Path -LiteralPath $destFile) {
                            $idx++
                            $destFile = Join-Path $dupDir ("{0}_{1}" -f $idx, [IO.Path]::GetFileName($d))
                        }
                        Invoke-WithRetry { [IO.File]::Move($d, $destFile) }
                        Write-Ok "已挪走重复副本 → $destFile"
                    } catch { Write-Warn "挪不动重复副本 $d（$($_.Exception.Message)），请手动删除它，否则插件可能加载两次。" }
                }
            } else {
                Write-Warn '保留重复副本可能导致插件加载两次、补丁冲突。建议手动删除上面列出的文件。'
            }
        }

        # 安装后核对（核对真正落在游戏目录里的文件 + JSON 可解析 + 引用的音频存在）。
        Write-Step '5. 安装后核验'
        $problems = @()
        foreach ($rel in $pkg.Hashes.Keys) {
            if ($useExistingCfg -and $rel -eq 'music_config.json') { continue }
            $p = Join-Path $dst ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { $problems += "缺少文件：$rel" }
            elseif ($pkg.Hashes[$rel] -and (Get-DirSha256 $p) -ne $pkg.Hashes[$rel]) { $problems += "文件内容不一致：$rel" }
        }
        $installedDll = Join-Path $dst $PluginDllName
        if (-not (Test-IsAssembly $installedDll $PluginAssembly)) { $problems += "目标位置的 $PluginDllName 不是有效的模组程序集。" }
        $installedVer = Get-DllVersionSafe $installedDll

        $cfgOnDisk = Join-Path $dst 'music_config.json'
        if (Test-Path -LiteralPath $cfgOnDisk -PathType Leaf) {
            try {
                $pc = Invoke-MusicConfigParse ([IO.File]::ReadAllText($cfgOnDisk, [Text.Encoding]::UTF8))
                $miss = @()
                foreach ($fv in $pc.TrackFiles) {
                    if ($fv -and -not (Test-Path -LiteralPath (Join-Path $dst "Music\$fv") -PathType Leaf) -and -not (Test-Path -LiteralPath (Join-Path $dst $fv) -PathType Leaf)) {
                        $miss += $fv
                    }
                }
                if ($miss.Count -gt 0) { Write-Warn "游戏目录内 music_config.json 引用的部分音频不存在（会回退原版音乐）：$($miss -join '、')" }
                else { Write-Ok '游戏目录内 music_config.json 语法与音频引用核验通过' }
            } catch { $problems += "游戏目录内 music_config.json 解析失败：$($_.Exception.Message)" }
        }

        if (-not (Test-Path -LiteralPath (Join-Path $gameRoot 'BepInEx\core\0Harmony.dll')) -and -not (Test-Path -LiteralPath (Join-Path $gameRoot 'BepInEx\core\0Harmony20.dll'))) {
            $problems += 'BepInEx\core 下缺少 HarmonyX（0Harmony.dll），模组无法正常加载。'
        }
        if (-not (Test-Doorstop $gameRoot)) { $problems += 'doorstop_config.ini 配置异常或未启用（BepInEx 可能无法随游戏启动），详见上方提示。' }

        return @{ Problems = $problems; TargetDir = $dst; Version = $installedVer; UsedExistingCfg = $useExistingCfg; Backup = $(if ($hadOld) { $oldBackup } else { $null }); SwitchStatePath = (Join-Path $gameRoot 'BepInEx\config\TruePantheonMusic.json') }
    } catch {
        # 清理尚未移入的暂存目录（旧目录已进备份的话 Switch-DirectoryAtomic 已处理回滚）。
        if (Test-Path -LiteralPath $staging) {
            try { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue } catch { }
        }
        throw
    }
}

function Uninstall-TruePantheonMusic([string]$gameRoot) {
    Write-Step '卸载 真正的万神殿音乐（TruePantheonMusic）'
    Assert-GameNotRunning $gameRoot
    Assert-Writable $gameRoot
    $dst = Join-Path $gameRoot "BepInEx\plugins\$PluginFolderName"
    $trash = Join-Path $gameRoot "BepInEx\TruePantheonMusic-backup\uninstall-$Stamp"
    $moved = $false
    if (Test-Path -LiteralPath $dst) {
        New-Item -ItemType Directory -Force (Split-Path $trash -Parent) | Out-Null
        Invoke-WithRetry { [IO.Directory]::Move($dst, $trash) }
        Write-Ok "已将插件文件夹从 plugins 移出（模组不再加载）：$trash"
        $moved = $true
    }
    $extra = @()
    foreach ($f in Get-ChildItem -LiteralPath (Join-Path $gameRoot 'BepInEx\plugins') -Recurse -Filter $PluginDllName -File -ErrorAction SilentlyContinue) {
        $extra += $f.FullName
    }
    foreach ($d in $extra) {
        Write-Warn "发现其他位置的副本（未删除）：$d"
    }
    if (-not $moved -and $extra.Count -eq 0) {
        Write-Warn "游戏目录里原本就没有安装本模组（$dst 不存在），无需卸载。"
    }
    $cfgState = Join-Path $gameRoot 'BepInEx\config\TruePantheonMusic.json'
    if (Test-Path -LiteralPath $cfgState) {
        Write-Info "开关存档保留未删：$cfgState（重装后开关状态会延续；不再需要可手动删除）。"
    }
    Write-Info '存档、BepInEx、织忆圣所和其他模组均未改动。备份文件夹确认不用后可手动删除。'
    return $true
}

# ─────────────────────────── 主流程与中文成败反馈 ───────────────────────────

try {
    Write-Host '============================================================' -ForegroundColor Cyan
    if ($Uninstall) { Write-Host "   真正的万神殿音乐（TruePantheonMusic）一键卸载" -ForegroundColor Cyan }
    else { Write-Host "   真正的万神殿音乐（TruePantheonMusic）一键安装" -ForegroundColor Cyan }
    Write-Host '============================================================' -ForegroundColor Cyan

    try { Start-Transcript -Path $script:LogTemp -Force | Out-Null; $script:Transcribing = $true } catch { }

    # 卸载模式或明确指定 -GameDir 时都可以先找游戏
    $script:gameFound = Find-Game
    $game = $script:gameFound

    Enter-InstallLock $game
    Assert-GameNotRunning $game

    if ($Uninstall) {
        Uninstall-TruePantheonMusic $game | Out-Null
        Write-Host ''
        Write-Host '====================【卸载完成】====================' -ForegroundColor Green
        Write-Host '  TruePantheonMusic 已不再由 BepInEx 加载。下次启动游戏即可生效。' -ForegroundColor Green
        $exitCode = 0
    } else {
        $pkg = Resolve-PackageSource
        $script:PkgVersion = $pkg.Version
        $envState = Test-Environment $game

        # 计划确认（先问、先下载，再动游戏目录）
        $dst = Join-Path $game "BepInEx\plugins\$PluginFolderName"
        Write-Step '安装计划'
        Write-Info "目标游戏：$game"
        Write-Info "模组来源：$($pkg.Dir)"
        Write-Info "安装位置：$dst"
        Write-Info "模组版本：$(if ($pkg.Version) { $pkg.Version } else { '未知' })（BepInEx 5 $(if ($envState.BepInExOk) { '已就绪' } else { '将自动安装' })）"
        if (-not $Yes) {
            if (-not (Ask-Yes '确认开始安装吗？' $true)) {
                Write-Host ''
                Write-Warn '你取消了安装，游戏目录未做任何改动。'
                $exitCode = 2
            } else { $exitCode = -1 }
        } else { $exitCode = -1 }

        if ($exitCode -eq -1) {
            Assert-Writable $game
            Install-BepInExIfNeeded $game $envState.BepInExOk $envState.BepZip

            # 下载期间游戏可能被用户打开了，动手前再查一次进程
            if (Test-TargetGameRunning $game) {
                Stop-WithError '安装过程中检测到目标游戏被启动。为避免文件占用冲突，已停止替换模组（游戏内原模组保持完整未动）。请关闭游戏后重新运行。'
            }

            $res = Install-TruePantheonMusic $game $pkg $envState
            if ($res.Problems.Count -gt 0) {
                Write-Host ''
                Write-Host '====================【安装失败】====================' -ForegroundColor Red
                Write-Host '  安装后的核验未通过，发现以下问题：' -ForegroundColor Red
                foreach ($p in $res.Problems) { Write-Host "    - $p" -ForegroundColor Red }
                Write-Host "  模组当前目录：$($res.TargetDir)" -ForegroundColor Yellow
                if ($res.Backup) { Write-Host "  旧版本备份目录：$($res.Backup)" -ForegroundColor Yellow }
                $exitCode = 1
            } else {
                Write-Host ''
                Write-Host '====================【安装成功】====================' -ForegroundColor Green
                Write-Host "  真正的万神殿音乐（TruePantheonMusic）$(if ($res.Version) { "v$($res.Version)" }) 已安装就绪！" -ForegroundColor Green
                Write-Info "安装目录：$($res.TargetDir)"
                Write-Info "配置文件：$(Join-Path $res.TargetDir 'music_config.json')$(if ($res.UsedExistingCfg) { '（保留了原有配置）' })"
                Write-Info "音效目录：$(Join-Path $res.TargetDir 'Music')"
                if ($res.Backup) { Write-Info "旧版备份：$($res.Backup)（进游戏确认正常后可手动删除）" }
                Write-Info ''
                Write-Info '使用说明：'
                Write-Info '  1. 直接通过 Steam（或你平时用的方式）启动游戏；首次安装 BepInEx 时启动会较慢。'
                Write-Info '  2. 进入游戏主菜单 → 选项 → 声音：确认有「真正的万神殿音乐」开关（默认开启）。'
                Write-Info '  3. 必须进入织忆圣所的万神殿（p1~p5 已配置的场次）才会按表格播放专属曲；休息点会恢复背景乐。'
                if (-not $envState.GodhomePresent) {
                    Write-Warn '再次提醒：当前游戏未检测到织忆圣所（Godhome），请先安装织忆圣所，否则本模组不会生效。'
                }
                $exitCode = 0
            }
        }
    }
} catch {
    Write-Host ''
    Write-Host '====================【操作失败】====================' -ForegroundColor Red
    Write-Host "  失败原因：$($_.Exception.Message)" -ForegroundColor Red
    Write-Host '  处理建议：解决上面提示的问题后重新双击 install.bat 即可（模组目录采用整目录替换与备份，不会残留半个模组）。' -ForegroundColor Yellow
    Write-Host '  若提示权限不足，请右键 install.bat →「以管理员身份运行」。若提示文件被占用，请关闭游戏和资源管理器预览窗格。' -ForegroundColor Yellow
    $exitCode = 1
} finally {
    Exit-InstallLock
    if ($script:Transcribing) {
        try { Stop-Transcript | Out-Null } catch { }
        if ($game -and (Test-Path -LiteralPath (Join-Path $game 'BepInEx'))) {
            try { Copy-Item -LiteralPath $script:LogTemp -Destination (Join-Path $game 'BepInEx\TruePantheonMusic-install.log') -Force -ErrorAction SilentlyContinue } catch { }
        }
    }
    if (Test-Path -LiteralPath $Work) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

if ($exitCode -eq 0) {
    Write-Host '  结果：成功（退出码 0）' -ForegroundColor Green
} elseif ($exitCode -eq 2) {
    Write-Host '  结果：已取消，未做修改（退出码 2）' -ForegroundColor Yellow
} else {
    Write-Host '  结果：失败（退出码 1）' -ForegroundColor Red
    Write-Host "  详细日志：$script:LogTemp" -ForegroundColor DarkGray
}
exit $exitCode
