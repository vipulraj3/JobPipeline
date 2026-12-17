// Recalculates the Match Score of open job openings from the last 30 days with the current scoring rules.
// Run after a scoring change: sf apex run -o jams-dev -f scripts/apex/jams-rescore-openings.apex
List<Job_Opening__c> openings = [
    SELECT Id FROM Job_Opening__c
    WHERE Status__c IN ('Verification Pending', 'Open', 'Shortlisted') AND Date_Discovered__c = LAST_N_DAYS:30
    LIMIT 2000
];
for (Job_Opening__c o : openings) {
    o.Match_Score__c = null; // the before-update trigger scores it again
}
update openings;
System.debug('RESCORE: ' + openings.size() + ' opening(s) rescored.');
for (Job_Opening__c o : [
    SELECT Name, Company__r.Name, Match_Score__c FROM Job_Opening__c
    WHERE Id IN :openings AND Match_Score__c >= 70 ORDER BY Match_Score__c DESC LIMIT 20
]) {
    System.debug('RESCORE 70+: ' + o.Match_Score__c + ' | ' + o.Company__r.Name + ' | ' + o.Name);
}
