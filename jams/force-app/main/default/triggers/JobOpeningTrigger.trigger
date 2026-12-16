trigger JobOpeningTrigger on Job_Opening__c (before insert, before update) {
    JobOpeningTriggerHandler.prepare(Trigger.new);
}
