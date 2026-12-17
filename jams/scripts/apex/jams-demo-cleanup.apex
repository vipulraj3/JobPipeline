// JAMS Phase 21: deletes only the dummy records made by jams-demo-seed.apex ("ZZ JAMS Demo" names).
// Run: sf apex run --file scripts/apex/jams-demo-cleanup.apex -o jams-dev | grep JAMSDEMO

void say(String text) { System.debug(LoggingLevel.ERROR, 'JAMSDEMO ' + text); }

List<Company__c> companies = [SELECT Id FROM Company__c WHERE Name LIKE 'ZZ JAMS Demo%'];
List<Job_Application__c> apps = [SELECT Id FROM Job_Application__c WHERE Company__c IN :companies];
List<Interview__c> interviews = [SELECT Id FROM Interview__c WHERE Job_Application__c IN :apps];
List<Communication_Log__c> logs = [SELECT Id FROM Communication_Log__c WHERE Job_Application__c IN :apps];
List<Referral__c> referrals = [SELECT Id FROM Referral__c WHERE Company__c IN :companies OR Name LIKE 'ZZ JAMS Demo%'];
List<Integration_Log__c> notes = [
    SELECT Id FROM Integration_Log__c WHERE Message__c LIKE 'ZZ JAMS Demo%' OR Application__c IN :apps
];
List<Job_Opening__c> openings = [SELECT Id FROM Job_Opening__c WHERE Company__c IN :companies OR Name LIKE 'ZZ JAMS Demo%'];
List<Recruiter__c> recruiters = [SELECT Id FROM Recruiter__c WHERE Company__c IN :companies OR Name LIKE 'ZZ JAMS Demo%'];

delete notes;
delete referrals;
delete interviews;
delete logs;
delete apps;
delete openings;
delete recruiters;
delete companies;

say('Deleted: ' + companies.size() + ' companies, ' + recruiters.size() + ' recruiters, ' + openings.size()
    + ' openings, ' + apps.size() + ' applications, ' + interviews.size() + ' interviews, ' + logs.size()
    + ' email logs, ' + referrals.size() + ' referrals, ' + notes.size() + ' integration logs.');
