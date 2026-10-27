#!/usr/bin/env python3
"""Export/verify TTML edge observations from the unchanged pinned C# sources."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import reference

FIXTURES = reference.PACKAGE / 'Tests/LyricifyLyricsHelperTests/Fixtures/TTMLReference'

def check():
    manifest = reference.read(FIXTURES / 'manifest.json')
    expected = reference.read(FIXTURES / 'expected.json')
    assert manifest['upstreamCommit'] == expected['upstreamCommit'] == reference.COMMIT
    assert [x['id'] for x in manifest['cases']] == [x['id'] for x in expected['cases']]
    for source, result in zip(manifest['cases'], expected['cases']):
        path = (FIXTURES / source['input']).resolve()
        assert path.is_relative_to(FIXTURES.resolve())
        data = path.read_bytes()
        assert result['inputBytes'] == len(data)
        assert result['inputSHA256'] == hashlib.sha256(data).hexdigest()
        assert source['rawType'] == result['rawType'] == 'Ttml'
        for key in ['ttmlWithDiagnostics', 'ttmlNoPronunciation', 'ttmlOriginalChinese', 'applePrepared']:
            assert result['observations'][key]['status'] == 'value'
    print(f"Verified {len(manifest['cases'])} TTML edge inputs and C# observation hashes")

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
        parser.error('--upstream is required for generation or verification')
    runner = reference.build(args.upstream, args.dotnet)
    with tempfile.TemporaryDirectory(prefix='ttml-reference-') as temporary:
        output = Path(temporary) / 'expected.json'
        subprocess.run(runner + [str(FIXTURES / 'manifest.json'), str(output)], check=True)
        if args.action == 'generate':
            shutil.copyfile(output, FIXTURES / 'expected.json')
        else:
            expected, actual = reference.read(FIXTURES / 'expected.json'), reference.read(output)
            expected.pop('environment', None)
            actual.pop('environment', None)
            if expected != actual:
                raise ValueError('Fresh C# TTML observations differ from committed fixtures')
            print('All fresh C# TTML edge observations match committed fixtures')
    check()

if __name__ == '__main__':
    main()
