"""Phase 25: adds the Outreach tab to the JAMS app, gives the JAMS User permission set access to the
new classes, field and tab, and adds the new test classes to deploy.sh. Inserts only; safe to run twice.
Run from ~/JobPipeline/jams."""
import os
import re
import sys

ok = True

def patch(path, label, func):
    global ok
    if not os.path.exists(path):
        print(label + ': file not found, skipped (' + path + ')')
        ok = False
        return
    s = open(path).read()
    new = func(s)
    if new is None:
        print(label + ': expected text not found, left as is')
        ok = False
    elif new == s:
        print(label + ': already up to date')
    else:
        open(path, 'w').write(new)
        print(label + ': ok')

def app(s):
    if '<tabs>JAMS_Outreach</tabs>' in s:
        return s
    anchor = '<tabs>JAMS_Ops</tabs>'
    if anchor not in s:
        m = list(re.finditer(r'[ \t]*<tabs>[^<]+</tabs>\n', s))
        if not m:
            return None
        end = m[-1].end()
        indent = re.match(r'[ \t]*', m[-1].group(0)).group(0)
        return s[:end] + indent + '<tabs>JAMS_Outreach</tabs>\n' + s[end:]
    line = [l for l in s.split('\n') if anchor in l][0]
    indent = line[:len(line) - len(line.lstrip())]
    return s.replace(line, line + '\n' + indent + '<tabs>JAMS_Outreach</tabs>', 1)

def insert_after_last(s, tag, block):
    close = '</' + tag + '>'
    i = s.rfind(close)
    if i < 0:
        return None
    j = s.find('\n', i) + 1
    return s[:j] + block + s[j:]

def permset(s):
    for cls in ['OutreachController', 'DashboardInsightsController']:
        if '<apexClass>' + cls + '</apexClass>' not in s:
            s = insert_after_last(s, 'classAccesses',
                '    <classAccesses>\n        <apexClass>' + cls + '</apexClass>\n        <enabled>true</enabled>\n    </classAccesses>\n')
            if s is None:
                return None
    if '<field>Job_Application__c.Outreach__c</field>' not in s:
        s = insert_after_last(s, 'fieldPermissions',
            '    <fieldPermissions>\n        <editable>true</editable>\n        <field>Job_Application__c.Outreach__c</field>\n'
            '        <readable>true</readable>\n    </fieldPermissions>\n')
        if s is None:
            return None
    if '<tab>JAMS_Outreach</tab>' not in s:
        s = insert_after_last(s, 'tabSettings',
            '    <tabSettings>\n        <tab>JAMS_Outreach</tab>\n        <visibility>Visible</visibility>\n    </tabSettings>\n')
    return s

def deploy(s):
    names = ['OutreachPlannerTest', 'RecruiterCsvImporterTest', 'OutreachSchedulerTest', 'OutreachControllerTest',
             'DashboardInsightsControllerTest']
    lines = s.split('\n')
    for i, line in enumerate(lines):
        if 'ResumeProfileTest' in line and line.rstrip().endswith('; do'):
            missing = [n for n in names if n not in line]
            if missing:
                head = line.rstrip()[:-len('; do')].rstrip()
                lines[i] = head + ' ' + ' '.join(missing) + '; do'
            return '\n'.join(lines)
    return s  # deploy.sh may run all local tests; nothing to add

patch('force-app/main/default/applications/JAMS.app-meta.xml', 'JAMS app', app)
patch('force-app/main/default/permissionsets/JAMS_User.permissionset-meta.xml', 'JAMS User permission set', permset)
patch(os.path.expanduser('~/JobPipeline/deploy.sh'), 'deploy.sh', deploy)
sys.exit(0 if ok else 1)
