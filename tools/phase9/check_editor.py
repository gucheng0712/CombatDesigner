"""Run the real editor on an isolated project and user profile."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / 'combat-designer'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('engine', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--window', action='store_true', help='Capture the live editor viewport')
    parser.add_argument('--movie', action='store_true', help='Also record the seven trial runs')
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix='combat-editor-') as temp:
        tmp = Path(temp).resolve()
        project = tmp / 'combat-designer'
        shutil.copytree(SOURCE, project, ignore=shutil.ignore_patterns('.godot', '.DS_Store'))
        profile = tmp / 'home'
        (profile / 'Library/Application Support/Godot/app_userdata/CombatDesigner/objectdb_snapshots').mkdir(parents=True)
        env = dict(os.environ, HOME=str(profile), APPDATA=str(profile), LOCALAPPDATA=str(profile),
                   XDG_CONFIG_HOME=str(profile), XDG_DATA_HOME=str(profile), XDG_CACHE_HOME=str(profile),
                   P9_MOVIE="1" if args.movie else "0", P9_SCRATCH=project.as_posix(), P9_EVIDENCE=out.as_posix())
        base = [str(args.engine.resolve()), '--path', str(project)]
        def run(name, options):
            log = out / (name + '.log')
            with log.open('wb') as destination:
                result = subprocess.run(base + options, env=env, timeout=240, stdout=destination, stderr=subprocess.STDOUT)
            text = log.read_text(errors='replace')
            if result.returncode or 'ERROR:' in text or 'FAIL ' in text:
                raise RuntimeError(f'Process {result.returncode}, check {log}')
            return text
        run('import', ['--headless', '--import'])
        addons = project / 'addons/verify'
        addons.mkdir()
        (project / '.phase9-scratch').touch()
        for file in ['editor_probe.gd', 'child.gd']:
            shutil.copy2(HERE / file, addons)
        (addons / 'plugin.cfg').write_text('[plugin]\nname="Editor check"\nauthor="CombatDesigner"\nversion="1"\nscript="editor_probe.gd"\n')
        settings = project / 'project.godot'
        content = settings.read_text()
        before = '"res://addons/combat_designer/editor/plugin.cfg"'
        if before not in content:
            raise ValueError('CombatDesigner plugin is missing')
        content = content.replace(before, before + ', "res://addons/verify/plugin.cfg"')
        settings.write_text(content + '\n[autoload]\nPhaseNineInput="*res://addons/verify/child.gd"\n')
        options = ['--editor', '--quit-after', '12000', '--language', 'zh_CN']
        options += ['--single-window', '--resolution', '1440x900'] if args.window or args.movie else ['--headless']
        text = run('editor', options)
        if 'P9_EDITOR checks=' not in text or 'failures=0' not in text:
            raise RuntimeError(f'Incomplete run, check {out / "editor.log"}')
        print('\n'.join(line for line in text.splitlines() if line.startswith('P9_')))


if __name__ == '__main__':
    main()
