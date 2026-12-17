// Deletes outreach applications that were only ever emailed in trial mode (to your test address),
// so those openings can be emailed for real later. Their email logs are deleted with them.
Set<Id> trialApps = new Set<Id>();
Set<Id> realApps = new Set<Id>();
for (Communication_Log__c l : [
    SELECT Job_Application__c, Test_Mode__c FROM Communication_Log__c
    WHERE Job_Application__r.Outreach__c = true AND Direction__c = 'Outbound'
]) {
    if (l.Test_Mode__c == true) {
        trialApps.add(l.Job_Application__c);
    } else {
        realApps.add(l.Job_Application__c);
    }
}
trialApps.removeAll(realApps);
List<Job_Application__c> toDelete = new List<Job_Application__c>();
for (Id appId : trialApps) {
    toDelete.add(new Job_Application__c(Id = appId));
}
delete toDelete;
System.debug(LoggingLevel.ERROR, 'TAG trial outreach applications deleted: ' + toDelete.size());
