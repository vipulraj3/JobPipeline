trigger CommunicationLogTrigger on Communication_Log__c (before insert, before update) {
    CommunicationLogSuggester.apply(Trigger.new, Trigger.oldMap);
}
