"""Phase 24 fix: brings back your own JobFeedJobTest (from before Phase 24) and adds only the
Jooble/JSearch changes to it. Run from ~/JobPipeline/jams. Safe to run twice."""
import subprocess
import sys

path = 'force-app/main/default/classes/JobFeedJobTest.cls'
old = subprocess.run(['git', 'show', 'HEAD~1:jams/' + path], capture_output=True, text=True)
if old.returncode != 0:
    print('Could not read the previous JobFeedJobTest from git: ' + old.stderr.strip())
    sys.exit(1)
s = old.stdout

a = "Assert.areEqual('digest', JobFeedJob.nextStep('adzuna'));"
if a not in s:
    print('Did not find the nextStep(adzuna) line. Paste: grep -n nextStep ' + path)
    sys.exit(1)
indent = s.split(a)[0].split('\n')[-1]
s = s.replace(a, "Assert.areEqual('jooble', JobFeedJob.nextStep('adzuna'));\n"
    + indent + "Assert.areEqual('jsearch', JobFeedJob.nextStep('jooble'));\n"
    + indent + "Assert.areEqual('digest', JobFeedJob.nextStep('jsearch'));")

new_test = '''
    @IsTest
    static void theJoobleAndJSearchStepsStopPoliteWhenNoKeysAreSet() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true);
        Test.startTest();
        new JobFeedJob('jooble').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('Jooble key is not set'), JobFeedJob.lastMessage);
        new JobFeedJob('jsearch').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('JSearch key is not set'), JobFeedJob.lastMessage);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }
}'''
end = s.rstrip()
if not end.endswith('}'):
    print('Unexpected end of file, nothing changed.')
    sys.exit(1)
s = end[:-1].rstrip() + '\n' + new_test + '\n'
open(path, 'w').write(s)
print('JobFeedJobTest: restored your version and added the Jooble/JSearch checks.')
