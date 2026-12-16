trigger JobApplicationTrigger on Job_Application__c (before insert, before update) {
    JobApplicationTriggerHandler.prepare(Trigger.new);
    ApplicationLifecycle.apply(Trigger.new, Trigger.oldMap);
}
