"""Adds the Phase 24 test classes to deploy.sh's test list. Safe to run twice."""
import os
import sys

path = os.path.expanduser('~/JobPipeline/deploy.sh')
new_tests = ['JoobleFeedTest', 'JSearchFeedTest', 'ResumeProfileTest']
lines = open(path).read().split('\n')
for i, line in enumerate(lines):
    if 'OpsCenterControllerTest' in line and line.rstrip().endswith('; do'):
        missing = [t for t in new_tests if t not in line]
        if missing:
            head = line.rstrip()[:-len('; do')].rstrip()
            lines[i] = head + ' ' + ' '.join(missing) + '; do'
            open(path, 'w').write('\n'.join(lines))
            print('deploy.sh: added ' + ', '.join(missing))
        else:
            print('deploy.sh: already up to date')
        sys.exit(0)
print('deploy.sh: test list line not found, nothing changed. Paste: grep -n "; do" ~/JobPipeline/deploy.sh')
sys.exit(1)
