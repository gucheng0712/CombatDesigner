# Prepare one release in a clean staging area using the GD-SNG binaries.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $EngineBin,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [string] $ProjectDirectory = (Join-Path $PSScriptRoot '../combat-designer'),
    [ValidateSet(1,2,3,4,5,6,7)][int] $Phase = 1,
    [ValidatePattern('^[A-Za-z0-9_-]+\.zip$')][string] $ArchiveName
)

$ErrorActionPreference = 'Stop'
$engine = (Resolve-Path -LiteralPath $EngineBin).Path
$project = (Resolve-Path -LiteralPath $ProjectDirectory).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
if ($out -eq $project -or $out.StartsWith($project.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Export outside the source project.'
}
$null = New-Item -ItemType Directory -Path $out -Force
$editor = Join-Path $engine 'godot.windows.editor.x86_64.console.exe'
$template = Join-Path $engine 'godot.windows.template_release.x86_64.exe'
$templateConsole = Join-Path $engine 'godot.windows.template_release.x86_64.console.exe'
$core = Join-Path $engine 'D3D12Core.dll'
$version = (& $editor --version | Out-String).Trim()
$templateVersion = (& $templateConsole --version | Out-String).Trim()
if ($version -ne $templateVersion -or $version -notmatch '^(?<config>.+)\.custom_build\.[0-9a-f]+$') {
    throw "GD-SNG editor/release template mismatch: $version / $templateVersion"
}
$stage = Join-Path ([IO.Path]::GetTempPath()) ('CombatDesigner-export-' + [guid]::NewGuid().ToString('N'))
$profile = Join-Path $stage 'profile'
$published = Join-Path $stage 'published'
$templates = Join-Path $profile ('Godot/export_templates/' + $Matches.config)
$null = New-Item -ItemType Directory -Path $published,$templates
Copy-Item -LiteralPath $template -Destination (Join-Path $templates 'windows_release_x86_64.exe')
Copy-Item -LiteralPath $core -Destination (Join-Path $templates 'D3D12Core.x86_64.dll')

$preset = "Phase $Phase Windows x86_64"
$exportLog = Join-Path $out 'export.log'
$oldProfile = $env:APPDATA
try {
    $env:APPDATA = $profile
    & $editor --headless --path $project --export-release $preset (Join-Path $published 'CombatDesigner.exe') *> $exportLog
    if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $exportLog -Pattern '^(SCRIPT )?ERROR:' -Quiet)) {
        throw "Export failed. See $exportLog"
    }
}
finally { $env:APPDATA = $oldProfile }
foreach ($name in 'CombatDesigner.exe','CombatDesigner.pck','D3D12Core.dll') {
    if (!(Test-Path -LiteralPath (Join-Path $published $name) -PathType Leaf)) { throw "Missing exported file: $name" }
}
if (-not $ArchiveName) { $ArchiveName = "CombatDesigner-phase$Phase-win64.zip" }
$archive = Join-Path $out $ArchiveName
Compress-Archive -Path (Join-Path $published '*') -DestinationPath $archive -CompressionLevel Optimal -Force
$record = [ordered]@{
    engine_version=$version; template_version=$templateVersion; mode='release'; architecture='x86_64'
    editor=$editor; editor_sha256=(Get-FileHash (Join-Path $engine 'godot.windows.editor.x86_64.exe')).Hash
    template=$template; template_sha256=(Get-FileHash $template).Hash
    d3d12_core_sha256=(Get-FileHash $core).Hash; preset=$preset
    preset_sha256=(Get-FileHash (Join-Path $project 'export_presets.cfg')).Hash
    project_git_head=(& git -C $project rev-parse HEAD)
    gd_sng_git_head=(& git -C $engine rev-parse HEAD)
    published_directory=$published; archive_name=(Split-Path $archive -Leaf); archive_sha256=(Get-FileHash $archive).Hash
}
if ($Phase -ge 2) {
    $sources = @(Get-ChildItem -LiteralPath $project -File -Force)
    foreach ($dir in 'addons','samples','tests') {
        $sources += Get-ChildItem -LiteralPath (Join-Path $project $dir) -Recurse -File
    }
    $manifest = @($sources | Where-Object {
        $_.Extension -in '.gd','.tscn','.tres','.uid','.svg','.import','.cfg','.godot','.py',
            '.glb','.png','.txt','.md'
    } | Sort-Object FullName | ForEach-Object {
        [ordered]@{path=[IO.Path]::GetRelativePath($project,$_.FullName).Replace('\','/'); sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}
    })
    $manifestPath = Join-Path $out 'project-files.json'
    ConvertTo-Json -InputObject $manifest | Set-Content -Encoding utf8 $manifestPath
    $record.project_files_sha256 = (Get-FileHash -LiteralPath $manifestPath).Hash
    $record.project_file_count = $manifest.Count
}
$record | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $out 'export-result.json')
Write-Output $archive
