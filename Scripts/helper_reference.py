#!/usr/bin/env python3
"""Export or verify general/model/optimization helper observations from C#."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile
import reference

TOOLS = reference.TOOLS / 'Helpers'
FIXTURE = reference.PACKAGE / 'Tests/LyricifyLyricsHelperTests/Fixtures/Helpers/expected.json'

def check():
    data = reference.read(FIXTURE)
    assert data['upstreamCommit'] == reference.COMMIT
    assert len(data['strings']) == 21 and len(data['optimizations']) == 9
    assert len(data['comparisons']) == 10 and len(data['timeBoundaries']) == 6
    assert data['comparisons'][6]['same'] is False and data['comparisons'][6]['trim'] is False
    assert data['modelContracts']['nilReset'] == data['modelContracts']['initial']
    print('Verified helper oracle shape, pinned commit and model sentinels')

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['check', 'generate', 'verify'])
    parser.add_argument('--upstream', type=Path)
    parser.add_argument('--dotnet', default=shutil.which('dotnet') or 'dotnet')
    args = parser.parse_args()
    if args.action == 'check':
        check()
        return
    if args.upstream is None:
        parser.error('--upstream is required for generation/verification')
    upstream = args.upstream.resolve()
    if reference.command(['git', '-C', upstream, 'rev-parse', 'HEAD']) != reference.COMMIT:
        raise ValueError('Reference checkout is not at the pinned commit')
    if reference.command(['git', '-C', upstream, 'status', '--porcelain']):
        raise ValueError('Reference checkout must be clean')
    restore = ['--no-restore'] if (TOOLS / 'obj/project.assets.json').exists() else ['--ignore-failed-sources']
    subprocess.run([args.dotnet, 'build', str(TOOLS / 'HelpersReference.csproj'), f'-p:UpstreamRoot={upstream}', *restore, '-v:q'], check=True)
    with tempfile.TemporaryDirectory(prefix='helper-reference-') as temporary:
        output = Path(temporary) / 'expected.json'
        subprocess.run([args.dotnet, str(TOOLS / 'bin/Debug/net8.0/HelpersReference.dll'), str(output)], check=True)
        if args.action == 'generate':
            FIXTURE.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(output, FIXTURE)
        else:
            if reference.read(FIXTURE) != reference.read(output):
                raise ValueError('Fresh C# helper observations differ from committed fixtures')
            print('Fresh C# helper observations match committed fixtures')
    check()

if __name__ == '__main__':
    main()
