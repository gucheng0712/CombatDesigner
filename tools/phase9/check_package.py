"""Verify the exact three-file ZIP and inspect the unencrypted GD-SNG PCK index."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import struct
import zipfile


def digest(data):
    return hashlib.sha256(data).hexdigest().upper()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def index(data):
    reader = io.BytesIO(data)
    magic, version, _, _, _, flags, _, offset = struct.unpack('<4s5IQQ', reader.read(40))
    require(magic == b'GDPC' and version == 4 and flags == 2, 'Expected plain Godot v4 PCK')
    reader.seek(offset)
    count, = struct.unpack('<I', reader.read(4))
    paths = []
    for _ in range(count):
        size, = struct.unpack('<I', reader.read(4))
        paths.append(reader.read(size).rstrip(b'\0').decode())
        reader.read(36)  # offset, size, md5, flags
    return paths


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument('directory', type=Path, help='Directory containing the export record and ZIP')
    cli.add_argument('--project', type=Path, help='Also verify the local project file hashes')
    cli.add_argument('--arsenal', action='store_true', help='Also require the three additional elite attacks')
    args = cli.parse_args()
    directory = args.directory
    meta = json.loads((directory / 'export-result.json').read_bytes())
    archive = directory / meta['archive_name']
    require(digest(archive.read_bytes()) == meta['archive_sha256'], 'Archive mismatch')
    sources = (directory / 'project-files.json').read_bytes()
    require(digest(sources) == meta['project_files_sha256'], 'Project file list mismatch')
    if args.project:
        for entry in json.loads(sources):
            path = (args.project / entry['path']).resolve()
            require(args.project.resolve() in path.parents, 'Invalid source path')
            require(digest(path.read_bytes()) == entry['sha256'], 'Changed file ' + entry['path'])
    files = {'CombatDesigner.exe': 'template_sha256', 'D3D12Core.dll': 'd3d12_core_sha256',
             'CombatDesigner.pck': 'pck_sha256'}
    with zipfile.ZipFile(archive) as package:
        require(sorted(package.namelist()) == sorted(files), 'Unexpected ZIP contents')
        for name, key in files.items():
            binary = package.read(name)
            require(digest(binary) == meta[key], 'File mismatch ' + name)
            if name.endswith('.pck'):
                paths = index(binary)
            else:
                require(binary.startswith(b'MZ'), 'Expected a Windows binary')
    forbidden = ['tests/', 'addons/combat_designer/editor/', 'test_trial', 'preview_adapter', 'addons/verify/']
    for name in paths:
        require(not any(token in name for token in forbidden), 'Unexpected PCK entry ' + name)
    for name in ['flow_trial.tscn', 'elite.tres', 'elite_graph.tres', 'elite_duel.gd', 'actions/ram.tres',
                 'actions/crush.tres', 'iris_graph.tres', 'sentinel_graph.tres']:
        require('samples/freestyle/' + name + '.remap' in paths, 'Missing ' + name)
    if args.arsenal:
        for move in ('sweep','leap','flurry'):
            require('samples/freestyle/actions/' + move + '.tres.remap' in paths, 'Missing ' + move)
        require(any(p.startswith('samples/freestyle/sweep_warning.gdshader') for p in paths), 'Missing sweep warning')
    require(sum(p.endswith('LICENSE.txt') for p in paths) >= 3, 'Missing motion licenses')
    print('Verified ZIP and 3 files including PCK with', len(paths), 'entries')
    print('ZIP', meta['archive_sha256'])
    print('PCK', meta['pck_sha256'])


if __name__ == '__main__':
    main()
