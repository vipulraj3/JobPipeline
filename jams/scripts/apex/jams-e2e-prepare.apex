// JAMS Phase 21: prepares the single real end-to-end test email. It SENDS NOTHING.
// 1. Sets the JAMS test recipient (every test-mode email goes only there).
// 2. Links your default Resume Version (its PDF) to demo application A and checks the PDF.
// 3. Refreshes demo application A's Initial Application draft from your real template.
// You then approve that draft yourself in the Ops Center, which is the only step that sends.
// Run: sf apex run --file scripts/apex/jams-e2e-prepare.apex -o jams-dev | grep JAMSE2E

// Set this to YOUR OWN mailbox before running. Never commit a real address.
// Leave it blank and the script refuses to run.
String TEST_RECIPIENT = '';

void say(String text) { System.debug(LoggingLevel.ERROR, 'JAMSE2E ' + text); }

if (String.isBlank(TEST_RECIPIENT)) {
    say('STOP: set TEST_RECIPIENT to your own email address at the top of this script. Nothing was changed.');
    return;
}

if (!JamsSettings.testMode()) {
    say('STOP: test mode is OFF. Nothing was changed.');
    return;
}

List<Job_Application__c> apps = [
    SELECT Id, Name FROM Job_Application__c
    WHERE Job_Opening__r.Name = 'ZZ JAMS Demo Salesforce Developer' LIMIT 1
];
if (apps.isEmpty()) {
    say('STOP: demo application A not found. Run jams-demo-seed.apex first.');
    return;
}
Job_Application__c appA = apps[0];

// Pick the resume version that actually has a file: the default one first, then the newest.
List<Resume_Version__c> allResumes = [
    SELECT Id, Name, Is_Default__c FROM Resume_Version__c ORDER BY Is_Default__c DESC, LastModifiedDate DESC LIMIT 50
];
if (allResumes.isEmpty()) {
    say('STOP: no Resume Version found. Create one and upload your PDF to its Files list.');
    return;
}
Map<Id, Resume_Version__c> byId = new Map<Id, Resume_Version__c>(allResumes);
Map<Id, Integer> fileCount = new Map<Id, Integer>();
for (ContentDocumentLink link : [
    SELECT LinkedEntityId FROM ContentDocumentLink WHERE LinkedEntityId IN :byId.keySet()
]) {
    Integer n = fileCount.get(link.LinkedEntityId);
    fileCount.put(link.LinkedEntityId, n == null ? 1 : n + 1);
}
Resume_Version__c chosen;
for (Resume_Version__c r : allResumes) {
    Integer n = fileCount.get(r.Id) == null ? 0 : fileCount.get(r.Id);
    say('Resume Version "' + r.Name + '"' + (r.Is_Default__c ? ' (default)' : '') + ': ' + n + ' file(s)');
    if (chosen == null && n > 0) {
        chosen = r;
    }
}
if (chosen == null) {
    say('STOP: none of your Resume Versions has a file linked. Open the record, use Upload Files in its Files list.');
    return;
}
ResumeFileService.ResumeFile file;
try {
    file = ResumeFileService.load(chosen.Id);
} catch (ResumeFileService.ResumeException e) {
    say('STOP: resume "' + chosen.Name + '" problem: ' + e.getMessage());
    return;
}
List<Resume_Version__c> resumes = new List<Resume_Version__c>{ chosen };

JAMS_Test_Setting__c setting = JAMS_Test_Setting__c.getOrgDefaults();
setting.Test_Recipient__c = TEST_RECIPIENT;
upsert setting;

update new Job_Application__c(Id = appA.Id, Resume_Version__c = resumes[0].Id);

EmailDraftService.DraftResult draft = EmailDraftService.saveDraft(appA.Id, 'Initial Application');

say('Test recipient set to ' + TEST_RECIPIENT);
say('Resume attached to application ' + appA.Name + ': "' + resumes[0].Name + '" -> ' + file.fileName
    + ' (' + (file.sizeBytes / 1024) + ' KB)');
say('Draft: ' + draft.message);
if (draft.saved) {
    Communication_Log__c d = [SELECT Subject__c, To_Email__c FROM Communication_Log__c WHERE Id = :draft.logId];
    say('Draft subject: "' + d.Subject__c + '" (written for ' + d.To_Email__c + ', will go to ' + TEST_RECIPIENT + ')');
}
say('Nothing was sent. Next: Ops Center > Check Gmail > Approve and send test on this draft.');
