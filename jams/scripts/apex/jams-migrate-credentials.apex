// One-time: copies the job-feed keys out of the old plain-text custom settings into the
// JAMS Credential record, where they are stored encrypted. Run once, then delete the old
// custom settings in Setup. Safe to re-run: it updates the same record.
// Note: anonymous Apex cannot use WITH SYSTEM_MODE, so this relies on the JAMS_User
// permission set granting field access.
// Run: sf apex run --file scripts/apex/jams-migrate-credentials.apex -o jams-dev | grep JAMSMIG
void say(String s) { System.debug(LoggingLevel.ERROR, 'JAMSMIG ' + s); }

Adzuna_Credential__c adz = Adzuna_Credential__c.getOrgDefaults();
Job_Feed_Key__c feed = Job_Feed_Key__c.getOrgDefaults();

List<JAMS_Credential__c> existing = [
    SELECT Id FROM JAMS_Credential__c WHERE Name = 'Default' LIMIT 1
];
JAMS_Credential__c c = existing.isEmpty() ? new JAMS_Credential__c(Name = 'Default') : existing[0];

Integer moved = 0;
if (adz != null && String.isNotBlank(adz.App_Id__c))  { c.Adzuna_App_Id__c  = adz.App_Id__c.trim();  moved++; }
if (adz != null && String.isNotBlank(adz.App_Key__c)) { c.Adzuna_App_Key__c = adz.App_Key__c.trim(); moved++; }
if (feed != null && String.isNotBlank(feed.Jooble_Key__c))  { c.Jooble_Key__c  = feed.Jooble_Key__c.trim();  moved++; }
if (feed != null && String.isNotBlank(feed.JSearch_Key__c)) { c.JSearch_Key__c = feed.JSearch_Key__c.trim(); moved++; }

upsert c;
say('Record ' + (existing.isEmpty() ? 'created' : 'updated') + ': ' + c.Id);
say(moved + ' value(s) copied across. Values are not printed.');

JAMS_Credential__c check = [
    SELECT Adzuna_App_Id__c, Adzuna_App_Key__c, Jooble_Key__c, JSearch_Key__c
    FROM JAMS_Credential__c WHERE Id = :c.Id
];
say('Adzuna App Id .. ' + (String.isBlank(check.Adzuna_App_Id__c)  ? 'EMPTY' : 'set'));
say('Adzuna App Key . ' + (String.isBlank(check.Adzuna_App_Key__c) ? 'EMPTY' : 'set (encrypted)'));
say('Jooble Key ..... ' + (String.isBlank(check.Jooble_Key__c)     ? 'EMPTY' : 'set (encrypted)'));
say('JSearch Key .... ' + (String.isBlank(check.JSearch_Key__c)    ? 'EMPTY - use the JAMS_JSearch named credential instead' : 'set (encrypted, fallback only)'));
say('Next: delete the old Adzuna Credential and Job Feed Keys custom settings in Setup.');
