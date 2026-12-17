# Run the portable rule fixtures and the one playable sample separately.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $EngineBin,
    [string] $OutputDirectory = (Join-Path $PSScriptRoot '../build/roles/blade-court/tests')
)
$ErrorActionPreference = 'Stop'
$editor = Join-Path $EngineBin 'godot.windows.editor.x86_64.console.exe'
if ($IsMacOS) { $editor = Join-Path $EngineBin 'godot.macos.editor.arm64' }
$project = (Resolve-Path (Join-Path $PSScriptRoot '../combat-designer')).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
$null = New-Item -ItemType Directory -Force -Path $out
$fixtures = Join-Path $out ('fixtures-' + [guid]::NewGuid().ToString('N'))

function Invoke-CombatChecks([string] $Entry, [string[]] $Options = @()) {
    $name = $Entry.Replace('/','-')
    $log = Join-Path $out "$name.log"
    $arguments = @('--headless','--path',$project)
    if ($Entry -eq 'import') {
        $arguments += '--import'
    } else {
        $arguments += @('--fixed-fps','60')
        if ($Entry.EndsWith('.gd')) { $arguments += '--script' }
        $arguments += "res://tests/$Entry"
        if ($Options.Count) { $arguments += @('--') + $Options }
    }
    & $editor @arguments *> $log
    if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $log -Pattern '^(SCRIPT )?ERROR:|^FAIL ' -Quiet)) {
        Get-Content -LiteralPath $log -Tail 10
        throw "$Entry failed. See $log"
    }
    Write-Output "PASS $Entry"
}

Invoke-CombatChecks 'import'
foreach ($suite in @('phase1/run_rules.gd','phase2/collision_suite.tscn','phase2/fight_check.tscn',
    'phase2/input_motion_check.tscn','phase3/document_check.gd','phase4/run_graph_rules.gd')) {
    Invoke-CombatChecks $suite @("--evidence-dir=$out/$($suite.Replace('/','-'))")
}
Invoke-CombatChecks 'phase3/prepare_fixtures.gd' @("--fixtures=$fixtures")
Invoke-CombatChecks 'phase3/authoring_runtime_check.tscn' @("--fixtures=$fixtures","--evidence-dir=$out/authoring")
Invoke-CombatChecks 'phase4/charge_check.gd' @("$out/charge.json")
Invoke-CombatChecks 'phase5/air/rule_edges.gd'
Invoke-CombatChecks 'phase5/motion/run.gd' @("--out=$out/motion")
Invoke-CombatChecks 'phase5/poses/pose_suite.tscn' @("--pose-output=$out/poses")
foreach ($suite in @('phase6/rules.gd','phase7/rules.gd','phase8/rules.gd','phase8/edges.gd','phase8/editor.gd',
    'freestyle/flow_check.gd','freestyle/courtyard_check.gd')) {
    Invoke-CombatChecks $suite
}
foreach ($suite in @('phase9/duel_check.gd','phase9/editor_check.gd','phase9/play_check.gd',
    'phase9/impact_check.gd','phase9/impact_reaction_check.gd','phase9/impact_camera.gd','phase9/impact_editor_check.gd')) {
    Invoke-CombatChecks $suite @("--evidence-dir=$out/phase9")
}
foreach ($suite in @('phase10/assassin_graph_check.gd','phase10/stealth_check.gd','phase10/air_combo_check.gd',
    'phase10/assassin_presentation_check.gd','phase10/pose_check.gd','phase10/test_trial_check.gd',
    'phase10/decoy_check.gd','phase10/ground_editor_check.gd','phase10/duel_check.gd')) {
    Invoke-CombatChecks $suite @("--evidence-dir=$out/phase10")
}
Invoke-CombatChecks 'phase10/ground_check.gd' @("--evidence-dir=$out/phase10/ground")
Invoke-CombatChecks 'phase10/sky_check.gd' @("--evidence-dir=$out/phase10/sky")
Invoke-CombatChecks 'phase10/finale_check.gd' @("--evidence-dir=$out/phase10/finale")
Invoke-CombatChecks 'phase10/finale_editor_check.gd' @("--evidence-dir=$out/phase10/finale")
