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
note('Settings', 'Test recipient = ' + (t == null || String.isBlank(t.Test_Recipient__c) ? '(connected mailbox)' : t.Test_Recipient__c));

// 2. Who can use JAMS.
List<PermissionSetAssignment> assigned = [
    SELECT Assignee.Username, Assignee.IsActive FROM PermissionSetAssignment WHERE PermissionSet.Name = 'JAMS_User'
];
ok('Access', assigned.size() <= 2, assigned.size() + ' user(s) have the JAMS_User permission set');
for (PermissionSetAssignment a : assigned) {
    note('Access', 'JAMS_User: ' + a.Assignee.Username + (a.Assignee.IsActive ? '' : ' (inactive)'));
}
Integer activeUsers = [SELECT COUNT() FROM User WHERE IsActive = true AND UserType = 'Standard'];
note('Access', activeUsers + ' active standard user(s) in the org');

// 3. Secrets: present or not, never their values.
Adzuna_Credential__c adz = Adzuna_Credential__c.getOrgDefaults();
Boolean adzSet = adz != null && String.isNotBlank(adz.App_Id__c) && String.isNotBlank(adz.App_Key__c);
note('Secrets', 'Adzuna keys are ' + (adzSet ? 'set (values not shown)' : 'not set'));
for (NamedCredential nc : [SELECT DeveloperName, Endpoint FROM NamedCredential]) {
    ok('Secrets', nc.Endpoint != null && nc.Endpoint.startsWith('https://'),
        'Named Credential ' + nc.DeveloperName + ' -> ' + nc.Endpoint);
}

// 4. Logs must not hold secrets or message bodies.
// Long text fields can't be filtered in SOQL, so scan the newest rows in Apex.
List<String> markers = new List<String>{ 'app_key', 'bearer ', 'access_token', 'refresh_token', 'client_secret' };
Integer leaky = 0;
for (Integration_Log__c l : [SELECT Message__c FROM Integration_Log__c ORDER BY CreatedDate DESC LIMIT 5000]) {
    String m = l.Message__c == null ? '' : l.Message__c.toLowerCase();
    for (String k : markers) { if (m.contains(k)) { leaky++; break; } }
}
ok('Logs', leaky == 0, leaky + ' integration log(s) contain token or key text');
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
    if (body.contains('Database.query(') || body.contains('Database.countQuery(')) { dynamicSoql.add(c.Name); }
}
note('Code', classes + ' Apex classes scanned');
ok('Code', noSharing.isEmpty(), 'Classes without "with sharing": ' + (noSharing.isEmpty() ? 'none' : String.join(noSharing, ', ')));
ok('Code', debugs.isEmpty(), 'Non-test classes with System.debug: ' + (debugs.isEmpty() ? 'none' : String.join(debugs, ', ')));
ok('Code', dynamicSoql.isEmpty(), 'String-built SOQL (Database.query): ' + (dynamicSoql.isEmpty() ? 'none' : String.join(dynamicSoql, ', ')));

// 6. Scheduled jobs.
for (CronTrigger ct : [SELECT CronJobDetail.Name, NextFireTime FROM CronTrigger WHERE CronJobDetail.Name LIKE 'JAMS%']) {
    note('Jobs', ct.CronJobDetail.Name + ' next ' + ct.NextFireTime);
}
note('Done', 'WARN lines are worth a look; INFO lines are for the record.');
