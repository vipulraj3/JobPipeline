trigger InterviewTrigger on Interview__c (after insert, after update) {
    InterviewTriggerHandler.afterSave(Trigger.new, Trigger.oldMap);
}
