// JAMS Phase 22: read-only security check of jams-dev. It changes nothing and never prints a secret value.
// Run: sf apex run --file scripts/apex/jams-security-check.apex -o jams-dev | grep JAMSSEC

void ok(String area, Boolean pass, String detail) {
    System.debug(LoggingLevel.ERROR, 'JAMSSEC ' + (pass ? 'PASS' : 'WARN') + ' | ' + area + ' | ' + detail);
}
void note(String area, String detail) {
    System.debug(LoggingLevel.ERROR, 'JAMSSEC INFO | ' + area + ' | ' + detail);
}

// 1. Safety switches.
ok('Settings', JamsSettings.testMode(), 'Test mode ' + (JamsSettings.testMode() ? 'ON' : 'OFF'));
ok('Settings', !JamsSettings.automationEnabled(), 'Automation ' + (JamsSettings.automationEnabled() ? 'ON' : 'OFF'));
ok('Settings', JamsSettings.dailySendCap() <= 20, 'Daily send cap = ' + JamsSettings.dailySendCap());
JAMS_Test_Setting__c t = JAMS_Test_Setting__c.getOrgDefaults();
// Presence only. Printing the address put real PII in a log this script calls secret-free.
note('Settings', 'Test recipient is ' + (t == null || String.isBlank(t.Test_Recipient__c) ? 'not set (connected mailbox)' : 'set'));

// 2. Who can use JAMS.
List<PermissionSetAssignment> assigned = [
    SELECT Assignee.Username, Assignee.IsActive FROM PermissionSetAssignment WHERE PermissionSet.Name = 'JAMS_User'
];
ok('Access', assigned.size() <= 2, assigned.size() + ' user(s) have the JAMS_User permission set');
for (PermissionSetAssignment a : assigned) {
    // Username masked: enough to spot an unexpected assignee without logging the address.
    String u = a.Assignee.Username;
    note('Access', 'JAMS_User: ' + u.left(3) + '***@' + u.substringAfter('@') + (a.Assignee.IsActive ? '' : ' (inactive)'));
}
Integer activeUsers = [SELECT COUNT() FROM User WHERE IsActive = true AND UserType = 'Standard'];
note('Access', activeUsers + ' active standard user(s) in the org');

// 3. Secrets: present or not, never their values.
Adzuna_Credential__c adz = Adzuna_Credential__c.getOrgDefaults();
Boolean adzSet = adz != null && String.isNotBlank(adz.App_Id__c) && String.isNotBlank(adz.App_Key__c);
note('Secrets', 'Adzuna keys are ' + (adzSet ? 'set (values not shown)' : 'not set'));
for (NamedCredential nc : [SELECT DeveloperName, Endpoint FROM NamedCredential]) {
    // API 68 credentials keep the URL in a parameter, so Endpoint reads null. Presence is the check.
    note('Secrets', 'Named Credential ' + nc.DeveloperName
        + (nc.Endpoint == null ? ' (url in a named credential parameter)' : ' -> ' + nc.Endpoint));
}
ok('Secrets', ![SELECT Id FROM NamedCredential WHERE DeveloperName = 'JAMS_JSearch'].isEmpty(),
    'JSearch uses a named credential, so its key never enters Apex');

// 4. Logs must not hold secrets or message bodies.
// Long text fields can't be filtered in SOQL, so scan the newest rows in Apex.
List<String> markers = new List<String>{ 'app_key', 'bearer ', 'access_token', 'refresh_token', 'client_secret' };
Integer leaky = 0;
for (Integration_Log__c l : [SELECT Message__c FROM Integration_Log__c ORDER BY CreatedDate DESC LIMIT 5000]) {
    String m = l.Message__c == null ? '' : l.Message__c.toLowerCase();
    for (String k : markers) { if (m.contains(k)) { leaky++; break; } }
}
ok('Logs', leaky == 0, leaky + ' integration log(s) contain token or key text');
note('Logs', 'NOTE: Adzuna and Jooble must put their key in the request URL, so it reaches the '
    + 'CALLOUT debug log. Keep CALLOUT logging off. JSearch is immune: its key stays in the named credential.');
Integer leakyErrors = 0;
for (Communication_Log__c l : [
    SELECT Error_Message__c FROM Communication_Log__c ORDER BY CreatedDate DESC LIMIT 5000
]) {
    String m = l.Error_Message__c == null ? '' : l.Error_Message__c.toLowerCase();
    if (m.contains('token') || m.contains('app_key') || m.contains('bearer ')) { leakyErrors++; }
}
ok('Logs', leakyErrors == 0, leakyErrors + ' email log error(s) contain token or key text');
Integer logCount = [SELECT COUNT() FROM Integration_Log__c];
note('Logs', logCount + ' integration log rows kept (no automatic purge yet)');

// 5. The Apex actually in the org: sharing, debug output, dynamic SOQL.
Integer classes = 0;
List<String> noSharing = new List<String>();
List<String> debugs = new List<String>();
List<String> dynamicSoql = new List<String>();
for (ApexClass c : [SELECT Name, Body FROM ApexClass WHERE NamespacePrefix = null]) {
    if (c.Body == null || c.Body == '(hidden)') { continue; }
    classes++;
    String body = c.Body;
    Boolean isTest = body.containsIgnoreCase('@IsTest');
    if (!isTest && !body.contains('with sharing') && !body.contains('inherited sharing')) { noSharing.add(c.Name); }
    if (body.contains('without sharing')) { noSharing.add(c.Name + ' (without sharing)'); }
    if (!isTest && body.contains('System.debug')) { debugs.add(c.Name); }
    // Prefix match: the old test for 'Database.query(' could not see queryWithBinds(,
    // which is what this codebase actually uses, so it always reported 'none'.
    if (body.containsIgnoreCase('database.query') || body.containsIgnoreCase('database.countquery')) {
        dynamicSoql.add(c.Name);
    }
}
note('Code', classes + ' Apex classes scanned');
ok('Code', noSharing.isEmpty(), 'Classes without "with sharing": ' + (noSharing.isEmpty() ? 'none' : String.join(noSharing, ', ')));
ok('Code', debugs.isEmpty(), 'Non-test classes with System.debug: ' + (debugs.isEmpty() ? 'none' : String.join(debugs, ', ')));
ok('Code', dynamicSoql.isEmpty(), 'String-built SOQL (Database.query): ' + (dynamicSoql.isEmpty() ? 'none' : String.join(dynamicSoql, ', ')));

// 5b. The permission set: the broadest grants, which this check used to ignore entirely.
List<String> broad = new List<String>();
for (ObjectPermissions op : [
    SELECT SobjectType, PermissionsViewAllRecords, PermissionsModifyAllRecords
    FROM ObjectPermissions
    WHERE ParentId IN (SELECT Id FROM PermissionSet WHERE Name = 'JAMS_User')
]) {
    if (op.PermissionsModifyAllRecords) { broad.add(op.SobjectType + ' (Modify All)'); }
    else if (op.PermissionsViewAllRecords) { broad.add(op.SobjectType + ' (View All)'); }
}
ok('Access', broad.isEmpty(),
    'View All / Modify All on: ' + (broad.isEmpty() ? 'nothing' : String.join(broad, ', '))
    + '. These override every "with sharing" class and WITH USER_MODE query.');

// 5c. Anything that is a key or secret must be encrypted, not plain text.
// Adzuna's App Id is a public application identifier, not a secret, so it is exempt by name.
// The old Adzuna_Credential__c / Job_Feed_Key__c custom settings are no longer read by any code:
// custom settings cannot hold Encrypted Text, which is why the keys moved to JAMS_Credential__c.
for (String setting : new List<String>{ 'JAMS_Credential__c', 'Adzuna_Credential__c', 'Job_Feed_Key__c' }) {
    if (!Schema.getGlobalDescribe().containsKey(setting)) { continue; }
    Schema.DescribeSObjectResult d = Schema.getGlobalDescribe().get(setting).getDescribe();
    for (Schema.SObjectField f : d.fields.getMap().values()) {
        Schema.DescribeFieldResult fd = f.getDescribe();
        if (!fd.isCustom()) { continue; }
        String n = fd.getName().toLowerCase();
        if (!(n.contains('key') || n.contains('secret') || n.contains('token'))) { continue; }
        Boolean encrypted = fd.getType() == Schema.DisplayType.EncryptedString;
        // Classic Encrypted Fields are not enabled in this Developer Edition org: deploying
        // EncryptedText fails with "Invalid data type". Until that is enabled, these keys are
        // plain text and readable by anyone who can open Setup. Reported, not hidden.
        Boolean live = setting == 'JAMS_Credential__c';
        ok('Secrets', encrypted || !live, setting + '.' + fd.getName() + ' is '
            + (encrypted ? 'encrypted' : 'plain text')
            + (live ? '' : ' (legacy setting, no longer read - safe to delete in Setup)'));
    }
}

// 6. Scheduled jobs.
for (CronTrigger ct : [SELECT CronJobDetail.Name, NextFireTime FROM CronTrigger WHERE CronJobDetail.Name LIKE 'JAMS%']) {
    note('Jobs', ct.CronJobDetail.Name + ' next ' + ct.NextFireTime);
}
note('Done', 'WARN lines are worth a look; INFO lines are for the record.');
