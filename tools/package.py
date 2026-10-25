#!/usr/bin/env python3
"""Deterministic installable module ZIP. No debug/build dependencies in payload."""
from pathlib import Path
import hashlib, zipfile
ROOT=Path(__file__).resolve().parents[1]
module=ROOT/'FolderHide'
version=dict(line.split('=',1) for line in (module/'module.prop').read_text().splitlines() if '=' in line)['version']
out=ROOT/'dist'/f'FolderHide-{version}.zip';out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as z:
    for p in sorted(module.rglob('*')):
        if p.is_file():
            entry=zipfile.ZipInfo(p.relative_to(module).as_posix(),date_time=(2026,1,1,0,0,0))
            entry.compress_type=zipfile.ZIP_DEFLATED
            entry.external_attr=(0o100755 if p.suffix=='.sh' else 0o100644)<<16
            z.writestr(entry,p.read_bytes())
with zipfile.ZipFile(out) as z:
    assert z.testzip() is None
    for required in ['module.prop','customize.sh','action.sh','service.sh','webroot/js/bridge.js','scripts/namespace-worker.sh']:
        assert required in z.namelist(),required
    assert not any(n.startswith('FolderHide/') for n in z.namelist())
print(f'{out.relative_to(ROOT)}  {out.stat().st_size} bytes  sha256={hashlib.sha256(out.read_bytes()).hexdigest()}')
