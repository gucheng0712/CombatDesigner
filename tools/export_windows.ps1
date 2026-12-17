# Prepare one release in a clean staging area using the GD-SNG binaries.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $EngineBin,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [string] $ProjectDirectory = (Join-Path $PSScriptRoot '../combat-designer'),
    [switch] $UsePhase8Template,
    [ValidatePattern('^[A-Za-z0-9_-]+\.zip$')][string] $ArchiveName = "CombatDesigner-freestyle-win64.zip"
)

$ErrorActionPreference = 'Stop'
$engine = (Resolve-Path -LiteralPath $EngineBin).Path
$project = (Resolve-Path -LiteralPath $ProjectDirectory).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
if ($out -eq $project -or $out.StartsWith($project + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Export outside the source project.'
}
$null = New-Item -ItemType Directory -Path $out -Force
$editor = Join-Path $engine 'godot.windows.editor.x86_64.console.exe'
$template = Join-Path $engine 'godot.windows.template_release.x86_64.exe'
$templateConsole = Join-Path $engine 'godot.windows.template_release.x86_64.console.exe'
$core = Join-Path $engine 'D3D12Core.dll'
$editorBinary = Join-Path $engine 'godot.windows.editor.x86_64.exe'
$stage = Join-Path ([IO.Path]::GetTempPath()) ('CombatDesigner-export-' + [guid]::NewGuid().ToString('N'))
$profile = Join-Path $stage 'profile'
$templateRoot = $profile
$origin = 'local GD-SNG build'
if ($UsePhase8Template) {
    if (!$IsMacOS) { throw 'Use the local GD-SNG binaries on Windows.' }
    $editor = $editorBinary = Join-Path $engine 'godot.macos.editor.arm64'
    $templateRoot = Join-Path $profile 'Library/Application Support'
    $base = Join-Path $PSScriptRoot '../docs/godot/evidence/phase8'
    $candidate = Join-Path $base 'candidate/windows'
    $source = Get-Content -Raw -LiteralPath (Join-Path $candidate 'export-result.json') | ConvertFrom-Json
    $digest = (Get-Content -Raw -LiteralPath (Join-Path $base 'manifest.json') | ConvertFrom-Json).archive
    $package = Join-Path $candidate 'CombatDesigner-phase8-win64.zip'
    if ((Get-FileHash $package).Hash -ne $digest -or $source.archive_sha256 -ne $digest) {
        throw 'Phase 8 archive mismatch.'
    }
    $unpacked = Join-Path $stage 'template'
    Expand-Archive -LiteralPath $package -DestinationPath $unpacked
    $template = Join-Path $unpacked 'CombatDesigner.exe'
    $core = Join-Path $unpacked 'D3D12Core.dll'
    if ((Get-FileHash $template).Hash -ne $source.template_sha256 -or (Get-FileHash $core).Hash -ne $source.d3d12_core_sha256) {
        throw 'Archived Windows runtime mismatch.'
    }
    $templateVersion = $source.template_version
    $origin = "phase8 Windows runtime from $digest"
} else {
    $templateVersion = (& $templateConsole --version | Out-String).Trim()
}
$version = (& $editor --version | Out-String).Trim()
if ($version -ne $templateVersion -or $version -notmatch '^(?<config>.+)\.custom_build\.[0-9a-f]+$') {
    throw "GD-SNG editor/release template mismatch: $version / $templateVersion"
}
$published = Join-Path $stage 'published'
$templates = Join-Path $templateRoot ('Godot/export_templates/' + $Matches.config)
$null = New-Item -ItemType Directory -Path $published,$templates
Copy-Item -LiteralPath $template -Destination (Join-Path $templates 'windows_release_x86_64.exe')
Copy-Item -LiteralPath $core -Destination (Join-Path $templates 'D3D12Core.x86_64.dll')

$preset = "Flow Trial Windows x86_64"
$exportLog = Join-Path $out 'export.log'
$oldProfile = $env:APPDATA
$oldHome = $env:HOME
try {
    $env:APPDATA = $profile
    if ($UsePhase8Template) {
        $env:HOME = $profile
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $templateRoot 'Godot/app_userdata/CombatDesigner/objectdb_snapshots')
    }
    & $editor --headless --path $project --export-release $preset (Join-Path $published 'CombatDesigner.exe') *> $exportLog
    if ($LASTEXITCODE -ne 0 -or (Select-String -LiteralPath $exportLog -Pattern '^(SCRIPT )?ERROR:' -Quiet)) {
        throw "Export failed. See $exportLog"
    }
}
finally { $env:APPDATA = $oldProfile; $env:HOME = $oldHome }
foreach ($name in 'CombatDesigner.exe','CombatDesigner.pck','D3D12Core.dll') {
    if (!(Test-Path -LiteralPath (Join-Path $published $name) -PathType Leaf)) { throw "Missing exported file: $name" }
}
$archive = Join-Path $out $ArchiveName
Compress-Archive -Path (Join-Path $published '*') -DestinationPath $archive -CompressionLevel Optimal -Force
$record = [ordered]@{
    engine_version=$version; template_version=$templateVersion; mode='release'; architecture='x86_64'
    editor=(Split-Path $editor -Leaf); editor_sha256=(Get-FileHash $editorBinary).Hash
    template=(Split-Path $template -Leaf); template_sha256=(Get-FileHash $template).Hash; template_origin=$origin
    d3d12_core_sha256=(Get-FileHash $core).Hash; preset=$preset
    preset_sha256=(Get-FileHash (Join-Path $project 'export_presets.cfg')).Hash
    project_git_head=(& git -C $project rev-parse HEAD)
    project_dirty=[bool](& git -C $project status --porcelain -- .)
    gd_sng_git_head=(& git -C $engine rev-parse HEAD)
    pck_sha256=(Get-FileHash (Join-Path $published 'CombatDesigner.pck')).Hash
    archive_name=(Split-Path $archive -Leaf); archive_sha256=(Get-FileHash $archive).Hash
}
if (!$UsePhase8Template) {
    $record.editor = $editor
    $record.template = $template
    $record.published_directory = $published
}
$sources = @(Get-ChildItem -LiteralPath $project -File -Force)
foreach ($dir in 'addons','samples','tests') {
    $sources += Get-ChildItem -LiteralPath (Join-Path $project $dir) -Recurse -File
}
$manifest = @($sources | Where-Object {
    $_.Extension -in '.gd','.tscn','.tres','.uid','.svg','.import','.cfg','.godot','.py',
        '.glb','.png','.txt','.md','.res','.gdshader','.gdshaderinc'
} | Sort-Object FullName | ForEach-Object {
    [ordered]@{path=[IO.Path]::GetRelativePath($project,$_.FullName).Replace('\','/'); sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}
})
$manifestPath = Join-Path $out 'project-files.json'
ConvertTo-Json -InputObject $manifest | Set-Content -Encoding utf8 $manifestPath
$record.project_files_sha256 = (Get-FileHash -LiteralPath $manifestPath).Hash
$record.project_file_count = $manifest.Count
$record | ConvertTo-Json | Set-Content -Encoding utf8 (Join-Path $out 'export-result.json')
Write-Output $archive
