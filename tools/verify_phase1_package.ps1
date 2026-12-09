# Run under PowerShell 7 on Windows from a graphical desktop.
[CmdletBinding(DefaultParameterSetName='Verify')]
param(
    [Parameter(Mandatory, ParameterSetName='Verify')][string] $Archive,
    [Parameter(Mandatory, ParameterSetName='Verify')][string] $EvidenceDirectory,
    [Parameter(Mandatory, ParameterSetName='Probe')][string] $ProbeLog,
    [string] $ProjectDirectory = (Join-Path $PSScriptRoot '../combat-designer')
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath $ProjectDirectory).Path
if ($PSCmdlet.ParameterSetName -eq 'Probe') {
    $checks = foreach ($relative in 'project.godot', 'samples/phase1/light_attack.tres', 'addons/combat_designer/behavior_library.gd') {
        $reason = 0
        try {
            $file = [IO.File]::OpenRead((Join-Path $project $relative))
            $file.Dispose()
        }
        catch {
            $reason = $_.Exception.GetBaseException().HResult -band 65535
        }
        [ordered]@{ file = $relative; win32_error = $reason; sharing_violation = ($reason -eq 32) }
    }
    [ordered]@{ process_id = $PID; checks = $checks } | ConvertTo-Json -Depth 4 | Set-Content -Encoding utf8 $ProbeLog
    if ($checks.sharing_violation -contains $false) { exit 1 }
    exit 0
}

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class PhaseOneWindow {
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr handle);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr handle, out Rect rect);
}
'@

$archivePath = (Resolve-Path -LiteralPath $Archive).Path
$evidence = [IO.Path]::GetFullPath($EvidenceDirectory)
$projectPrefix = $project.TrimEnd('\') + '\'
if ($evidence.StartsWith($projectPrefix, [StringComparison]::OrdinalIgnoreCase) -or $evidence -eq $project) {
    throw 'Keep evidence outside the source project.'
}
$null = New-Item -ItemType Directory -Force -Path $evidence
$runRoot = Join-Path ([IO.Path]::GetTempPath()) ('CombatDesigner-W4-' + [guid]::NewGuid().ToString('N'))
$release = Join-Path $runRoot 'release'
$profile = Join-Path $runRoot 'profile'
$null = New-Item -ItemType Directory -Path $release, $profile
Expand-Archive -LiteralPath $archivePath -DestinationPath $release
$executable = Join-Path $release 'CombatDesigner.exe'
$runtimeLog = Join-Path $runRoot 'runtime.log'
$expected = [ordered]@{ behavior_id = 'light_attack'; frame_count = 40; schema_version = 1 }

$locks = [Collections.Generic.List[IO.FileStream]]::new()
$game = $null
try {
    $sourceFiles = @(Get-ChildItem -LiteralPath $project -Recurse -Force -File | Sort-Object FullName)
    foreach ($source in $sourceFiles) {
        # Read-only handles, released in finally; includes the imported .godot cache.
        $locks.Add([IO.File]::Open($source.FullName, 'Open', 'Read', 'None'))
    }
    $sourceFiles | ForEach-Object { [IO.Path]::GetRelativePath($project, $_.FullName) } |
        Set-Content -Encoding utf8 (Join-Path $evidence 'locked-project-files.txt')
    $probePath = Join-Path $evidence 'source-read-probe.json'
    & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File $PSCommandPath -ProbeLog $probePath -ProjectDirectory $project
    if ($LASTEXITCODE -ne 0) { throw 'Independent source-read probe did not see sharing violations.' }

    $launch = [Diagnostics.ProcessStartInfo]::new($executable)
    $launch.WorkingDirectory = $release
    $launch.UseShellExecute = $false
    $launch.Environment['APPDATA'] = $profile
    $launch.Environment['LOCALAPPDATA'] = $profile
    foreach ($arg in '--verbose','--log-file',$runtimeLog,'--resolution','740x390','--max-fps','45','--quit-after','240') {
        $launch.ArgumentList.Add($arg)
    }
    $game = [Diagnostics.Process]::Start($launch)
    $timeout = [Diagnostics.Stopwatch]::StartNew()
    $ready = $false
    while (!$game.HasExited -and $timeout.Elapsed.TotalSeconds -lt 20) {
        $game.Refresh()
        if ($game.MainWindowHandle -ne [IntPtr]::Zero -and [PhaseOneWindow]::IsWindowVisible($game.MainWindowHandle)) {
            $ready = $true
            break
        }
        Start-Sleep -Milliseconds 120
    }
    if (!$ready) { throw "No visible game window. See $runtimeLog" }
    $handle = $game.MainWindowHandle
    $title = $game.MainWindowTitle
    if (![PhaseOneWindow]::IsWindowVisible($handle)) { throw 'Game window is hidden.' }
    $rect = [PhaseOneWindow+Rect]::new()
    if (![PhaseOneWindow]::GetClientRect($handle,[ref]$rect)) { throw 'Cannot read window extent.' }
    if (!$game.WaitForExit(25000) -or $game.ExitCode -ne 0) { throw 'Game failed to exit normally.' }
    $record = (Select-String -LiteralPath $runtimeLog -Pattern '^COMBAT_RESOURCE (.+)$').Matches.Groups[1].Value | ConvertFrom-Json
    if ($record.behavior_id -ne $expected.behavior_id -or $record.frame_count -ne $expected.frame_count -or
        $record.schema_version -ne $expected.schema_version -or $record.pid -ne $game.Id -or
        $record.resource_path -ne 'res://samples/phase1/light_attack.tres') { throw 'Unexpected runtime record.' }
    if (Select-String -LiteralPath $runtimeLog -Pattern '^(SCRIPT )?ERROR:' -Quiet) { throw 'Runtime logged an error.' }
    # Capture the same released scene in a second invocation using Godot's PNG
    # frame writer. Hardware-rendered D3D12 windows may return black to PrintWindow.
    $captureDir = Join-Path $runRoot 'frames'
    $null = New-Item -ItemType Directory -Path $captureDir
    $captureLog = Join-Path $runRoot 'capture.log'
    $launch.ArgumentList.Clear()
    foreach ($arg in '--log-file',$captureLog,'--resolution','740x390','--write-movie',(Join-Path $captureDir 'frame.png'),'--quit-after','4') {
        $launch.ArgumentList.Add($arg)
    }
    $capture = [Diagnostics.Process]::Start($launch)
    if (!$capture.WaitForExit(25000) -or $capture.ExitCode -ne 0) { throw 'Game frame capture failed.' }
    $frame = Get-ChildItem -LiteralPath $captureDir -Filter '*.png' | Sort-Object Name | Select-Object -Last 1
    if ($null -eq $frame) { throw "No frame written. See $captureLog" }
    Copy-Item -LiteralPath $frame.FullName -Destination (Join-Path $evidence 'launch.png')
    Copy-Item -LiteralPath $captureLog -Destination (Join-Path $evidence 'capture.log')
    $os = Get-CimInstance Win32_OperatingSystem
    $result = [ordered]@{
        result='pass'; checked_at=(Get-Date).ToString('o'); archive_sha256=(Get-FileHash $archivePath).Hash
        windows=$os.Caption; build=$os.BuildNumber; architecture=$os.OSArchitecture
        source=$project; source_read_lock_count=$locks.Count; source_access_probe='source-read-probe.json'
        working_directory=$release; executable=$executable; process_id=$game.Id; exit_code=$game.ExitCode
        window_title=$title; client_pixels=@($rect.Right,$rect.Bottom); expected=$expected; actual=$record
        capture_pid=$capture.Id; image_source='Godot PNG frame writer, same archive and source locks'
        files=@(Get-ChildItem -LiteralPath $release -File -Recurse | Sort-Object FullName | ForEach-Object {
            [ordered]@{name=[IO.Path]::GetRelativePath($release,$_.FullName); bytes=$_.Length; sha256=(Get-FileHash $_.FullName).Hash}
        })
    }
    $result | ConvertTo-Json -Depth 5 | Set-Content -Encoding utf8 (Join-Path $evidence 'windows-result.json')
}
finally {
    if ($null -ne $game -and !$game.HasExited) { $game.CloseMainWindow() | Out-Null; $game.WaitForExit(3000) | Out-Null }
    foreach ($lock in $locks) { $lock.Dispose() }
    if (Test-Path -LiteralPath $runtimeLog) { Copy-Item -LiteralPath $runtimeLog -Destination (Join-Path $evidence 'runtime.log') }
}
