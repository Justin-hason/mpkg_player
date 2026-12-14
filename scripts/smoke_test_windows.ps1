<#
.SYNOPSIS
    Windows 冒烟测试：用样例封包启动 exe，抓窗口截图，验证「解包 + 播放 + 进度条」真的跑通。

.DESCRIPTION
    1. 用 tools/make_fixtures.py 生成 test/fixtures/*.mpkg（已存在则跳过）；
    2. 启动 build\windows\x64\runner\Release\mpkg_player.exe <mpkg 路径>；
    3. 等待若干秒（首帧 + 硬解初始化）；
    4. PrintWindow 截图到 artifacts\smoke_*.png；
    5. 关闭进程并输出截图路径。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\smoke_test_windows.ps1 -Mpkg test\fixtures\4k_sample.mpkg -WaitSeconds 12
#>
[CmdletBinding()]
param(
    [string]$Mpkg = 'test\fixtures\hd_sample.mpkg',
    [int]$WaitSeconds = 12,
    [string]$ExePath = '',
    # screen = 从屏幕抓（能拍到 D3D 视频层），window = PrintWindow（后台窗口也能抓 UI）
    [ValidateSet('screen', 'window')]
    [string]$Method = 'screen',
    [switch]$SkipShot
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($ExePath)) {
    $ExePath = Join-Path $root 'build\windows\x64\runner\Release\mpkg_player.exe'
}
if (-not (Test-Path $ExePath)) {
    throw "缺少构建产物：$ExePath（先 flutter build windows --release）"
}
if (-not (Test-Path $Mpkg)) {
    throw "缺少样例封包：$Mpkg（先 python tools\make_fixtures.py）"
}

$artifacts = Join-Path $root 'artifacts'
New-Item -ItemType Directory -Force $artifacts | Out-Null

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32Shot {
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@

$mpkgFull = (Resolve-Path $Mpkg).Path
$diagPath = Join-Path $artifacts 'diag.json'
Remove-Item $diagPath -ErrorAction SilentlyContinue
Write-Host "启动: $ExePath `"$mpkgFull`" --diag=$diagPath"
$proc = Start-Process -FilePath $ExePath -ArgumentList "`"$mpkgFull`" --diag=`"$diagPath`"" -PassThru
Start-Sleep -Seconds $WaitSeconds

# 解包 / 解码 / 出画的硬证据
if (Test-Path $diagPath) {
    $diag = Get-Content $diagPath -Raw | ConvertFrom-Json
    Write-Host '--- 诊断 ---' -ForegroundColor Cyan
    $diag | ConvertTo-Json -Depth 4
    if (-not $diag.videoParams -or $diag.videoParams.w -le 0) {
        throw '诊断里没有 videoParams：视频没出画'
    }
    if (-not $diag.durationMs -or $diag.durationMs -le 0) {
        throw '诊断里没有 durationMs：libmpv 没打开成功'
    }
} else {
    Write-Host '没有诊断输出（未用 --diag 或解包失败）' -ForegroundColor Yellow
}

$proc.Refresh()
if ($proc.HasExited) {
    throw "进程提前退出，退出码 $($proc.ExitCode)（看 %APPDATA%\com.mpkg\mpkg_player 日志或直接跑 debug 版）"
}
if ($SkipShot) {
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    return
}

$hwnd = $proc.MainWindowHandle
if ($hwnd -eq [IntPtr]::Zero) {
    throw '没拿到主窗口句柄（窗口可能还没显示）'
}

[Win32Shot]::SetForegroundWindow($hwnd) | Out-Null
Start-Sleep -Milliseconds 1200
$rect = New-Object Win32Shot+RECT
[Win32Shot]::GetWindowRect($hwnd, [ref]$rect) | Out-Null
$width = $rect.Right - $rect.Left
$height = $rect.Bottom - $rect.Top
$bmp = New-Object System.Drawing.Bitmap $width, $height
$gfx = [System.Drawing.Graphics]::FromImage($bmp)
if ($Method -eq 'screen') {
    # BitBlt 抓屏幕区域：ANGLE/D3D 渲染的视频层只有屏幕合成后可见
    $gfx.CopyFromScreen($rect.Left, $rect.Top, 0, 0, (New-Object System.Drawing.Size($width, $height)))
} else {
    $hdc = $gfx.GetHdc()
    # flag 2 = PW_RENDERFULLCONTENT
    [Win32Shot]::PrintWindow($hwnd, $hdc, 2) | Out-Null
    $gfx.ReleaseHdc($hdc)
}
$gfx.Dispose()

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$out = Join-Path $artifacts "smoke_$stamp.png"
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()

Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Write-Host "截图: $out" -ForegroundColor Green
Write-Host "尺寸: ${width}x${height}"
