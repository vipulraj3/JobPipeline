/**
 * Before-save logic for Communication_Log__c: fills the suggestion fields on inbound messages.
 * Bulk-safe: no SOQL and no DML. It never changes the application and never sends anything.
 * On update it re-classifies only when the subject or body changed.
 */
public with sharing class CommunicationLogSuggester {
    public static void apply(List<Communication_Log__c> logs, Map<Id, Communication_Log__c> oldMap) {
        for (Communication_Log__c log : logs) {
            if (log.Direction__c != 'Inbound') {
                continue;
            }
            Communication_Log__c previous = (oldMap == null || log.Id == null) ? null : oldMap.get(log.Id);
            Boolean changed =
                previous == null ||
                previous.Subject__c != log.Subject__c ||
                previous.Body__c != log.Body__c ||
                previous.Direction__c != log.Direction__c;
            if (!changed) {
                continue;
            }
            ReplyClassifier.Result result = ReplyClassifier.classify(log.Subject__c, log.Body__c);
            log.Suggested_Category__c = result.category;
            log.Suggestion_Confidence__c = result.confidence;
            log.Suggestion_Reason__c = result.reason;
            log.Suggestion_Status__c = 'New';
        }
    }
}
