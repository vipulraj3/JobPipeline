"""Replaces PROGRESS.md and DECISIONS.md (wherever they are under ~/JobPipeline) with the
updated versions. Keeps a .bak copy of each old file. Run from anywhere."""
import os
import shutil
import sys

root = os.path.expanduser('~/JobPipeline')
here = os.path.dirname(os.path.abspath(__file__))
targets = {'progress': None, 'decision': None}
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in ('.git', 'node_modules', '.sf', '.sfdx')]
    for name in filenames:
        lower = name.lower()
        if not lower.endswith('.md'):
            continue
        for key in targets:
            if lower.startswith(key) and targets[key] is None:
                targets[key] = os.path.join(dirpath, name)

new_files = {'progress': 'PROGRESS.new.md', 'decision': 'DECISIONS.new.md'}
for key, found in targets.items():
    dest = found or os.path.join(root, 'PROGRESS.md' if key == 'progress' else 'DECISIONS.md')
    if found:
        shutil.copyfile(found, found + '.bak')
    shutil.copyfile(os.path.join(here, new_files[key]), dest)
    print(('updated ' if found else 'created ') + dest)
