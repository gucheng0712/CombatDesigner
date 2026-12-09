[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Executable,
    [Parameter(Mandatory)][ValidateSet('keyboard_mouse','joypad')][string]$Device,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [string]$ControllerModel,
    [ValidateSet('USB','Bluetooth','WirelessReceiver','Other')][string]$Connection
)
$ErrorActionPreference = 'Stop'
if ($Device -eq 'joypad' -and (!$ControllerModel -or !$Connection)) {
    throw '实体手柄采证需要实际型号 -ControllerModel 和连接方式 -Connection。'
}
$exe = (Resolve-Path -LiteralPath $Executable).Path
$dest = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path -LiteralPath (Join-Path $dest 'session.json')) {
    throw '请选择新的采集目录，以便保留已有记录。'
}
[IO.Directory]::CreateDirectory($dest) | Out-Null
$meta = [ordered]@{
    source = 'operator-identified physical hardware'
    selected_route = $Device
    controller_model = $ControllerModel
    connection = $Connection
    sha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
    executable = $exe
    started = (Get-Date).ToString('o')
}
$meta | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $dest 'operator.json') -Encoding utf8
Write-Host "将打开游戏。请单独用所选设备完成操作，关窗后保存本轮记录。"
Write-Host "1 复位，锁定，轻攻一，约第 15 帧轻点第二次进入轻攻二。"
Write-Host "2 选定时攻击预设，举防挡住后释放。锁定后绕敌侧移。"
Write-Host "3 待机对手前起跳，离地后按一次轻攻，等待下落、落地、恢复。"
Write-Host "4 键鼠测正向、斜向及鼠标换边，手柄测回中、半推、全推、按攻击后立刻回中。"
Write-Host "5 缓存复核路线、按键及世界步说明见 docs/godot/evidence/phase2/devices/实机复核.md。"
$startInfo = [Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName = $exe
$startInfo.WorkingDirectory = (Split-Path -Parent $exe)
$startInfo.UseShellExecute = $false
foreach ($argument in @('--', "--device-capture=$dest", "--device-source=physical_$Device")) {
    $startInfo.ArgumentList.Add($argument)
}
$proc = [Diagnostics.Process]::Start($startInfo)
$proc.WaitForExit()
$completion = Join-Path $dest 'completion.json'
if (!(Test-Path -LiteralPath $completion)) {
    throw "采集未正常结束，保留现场 $dest"
}
$summary = Get-Content -Raw -Encoding utf8 -LiteralPath $completion | ConvertFrom-Json
$index = [Collections.Generic.List[object]]::new()
$edgeCounts = @{}
$sourceCounts = @{}
$axes = [Collections.Generic.HashSet[string]]::new()
Get-Content -LiteralPath (Join-Path $dest 'steps.jsonl') -Encoding utf8 | ForEach-Object {
    $row = $_ | ConvertFrom-Json -AsHashtable
    foreach ($raw in $row.packet.raw) {
        $observedSource = [string]$raw.device
        $sourceCounts[$observedSource] = 1 + [int]$sourceCounts[$observedSource]
        if ($raw.type -eq 'joy_axis') {
            $axis = [Math]::Abs([double]$raw.value)
            $band = if ($axis -le 0.18) {'center'} elseif ($axis -lt 0.4) {'low'} elseif ($axis -le 0.65) {'half'} elseif ($axis -lt 0.98) {'high'} else {'full'}
            $axes.Add(('{0}/{1}/{2}' -f $raw.device_id,$raw.axis,$band)) | Out-Null
        }
    }
    foreach ($edge in $row.packet.inputs) {
        $key = '{0}/{1}/{2}' -f $edge.device,$edge.intent,$edge.pressed
        $edgeCounts[$key] = 1 + [int]$edgeCounts[$key]
    }
    foreach ($event in $row.report.events) {
        if ($event.kind -in @('transition','cost','hit','block','input_invalid','input_consume','input_expire')) {
            $index.Add([ordered]@{sample=$row.sample; step=$row.report.step; actor=$event.actor; event=$event})
        }
    }
}
[ordered]@{raw_events_by_device=$sourceCounts; acquired_edges=$edgeCounts; observed_axis_bands=@($axes | Sort-Object); timeline=$index.ToArray()} |
    ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $dest 'review-index.json') -Encoding utf8
$meta.ended = (Get-Date).ToString('o')
$meta.samples = $summary.samples
$meta.exit_code = $proc.ExitCode
$meta.recording_status = 'awaiting review against the marked actions and steps'
$meta | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $dest 'operator.json') -Encoding utf8
Write-Host "已保存 $($summary.samples) 步和连续画面，输出目录 $dest"


