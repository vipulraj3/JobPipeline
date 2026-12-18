/**
 * Backs the Reply Suggestions card on the Job Application page.
 * Lists inbound replies with their rule-based suggestion, and lets the user accept or dismiss one.
 * Accepting can also set the application status (Rejected or Offer), but only when the user
 * chooses that, and never for test-mode replies. Runs in user mode. Never sends email.
 */
public with sharing class ReplySuggestionController {
    @TestVisible
    private static Integer maxRows = 20;

    public class Item {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String subject;
        @AuraEnabled
        public Datetime receivedAt;
        @AuraEnabled
        public String category;
        @AuraEnabled
        public Integer confidence;
        @AuraEnabled
        public String reason;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Boolean testMode;
        @AuraEnabled
        public String suggestedApplicationStatus;

        public Item(Communication_Log__c log) {
            this.id = log.Id;
            this.name = log.Name;
            this.subject = log.Subject__c;
            this.receivedAt = log.Sent_At__c;
            this.category = log.Suggested_Category__c;
            this.confidence = log.Suggestion_Confidence__c == null
                ? null
                : log.Suggestion_Confidence__c.intValue();
            this.reason = log.Suggestion_Reason__c;
            this.status = log.Suggestion_Status__c;
            this.testMode = log.Test_Mode__c == true;
            this.suggestedApplicationStatus = this.testMode
                ? null
                : ReplyClassifier.applicationStatusFor(log.Suggested_Category__c);
        }
    }

    @AuraEnabled
    public static List<Item> getSuggestions(Id applicationId) {
        List<Item> items = new List<Item>();
        if (applicationId == null) {
            return items;
        }
        Integer rowLimit = maxRows;
        for (Communication_Log__c log : [
            SELECT
                Id,
                Name,
                Subject__c,
                Sent_At__c,
                Suggested_Category__c,
                Suggestion_Confidence__c,
                Suggestion_Reason__c,
                Suggestion_Status__c,
                Test_Mode__c
            FROM Communication_Log__c
            WHERE Job_Application__c = :applicationId AND Direction__c = 'Inbound'
            WITH USER_MODE
            ORDER BY Sent_At__c DESC NULLS LAST, CreatedDate DESC
            LIMIT :rowLimit
        ]) {
            items.add(new Item(log));
        }
        return items;
    }

    @AuraEnabled
    public static Item accept(Id logId, Boolean updateApplicationStatus) {
        Communication_Log__c log = load(logId);
        String newStatus = log.Test_Mode__c == true
            ? null
            : ReplyClassifier.applicationStatusFor(log.Suggested_Category__c);

        Savepoint sp = Database.setSavepoint();
        try {
            if (updateApplicationStatus == true && newStatus != null) {
                Database.update(
                    new List<Job_Application__c>{
                        new Job_Application__c(Id = log.Job_Application__c, Status__c = newStatus)
                    },
                    AccessLevel.USER_MODE
                );
            }
            Database.update(
                new List<Communication_Log__c>{
                    new Communication_Log__c(Id = log.Id, Suggestion_Status__c = 'Accepted')
                },
                AccessLevel.USER_MODE
            );
        } catch (DmlException e) {
            Database.rollback(sp);
            throw fail(e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(sp);
            throw fail(e.getMessage());
        }
        return new Item(load(logId));
    }

    @AuraEnabled
    public static Item dismiss(Id logId) {
        Communication_Log__c log = load(logId);
        try {
            Database.update(
                new List<Communication_Log__c>{
                    new Communication_Log__c(Id = log.Id, Suggestion_Status__c = 'Dismissed')
                },
                AccessLevel.USER_MODE
            );
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
        return new Item(load(logId));
    }

    private static Communication_Log__c load(Id logId) {
        if (logId == null) {
            throw fail('Choose a reply first.');
        }
        List<Communication_Log__c> rows = [
            SELECT
                Id,
                Name,
                Job_Application__c,
                Direction__c,
                Subject__c,
                Sent_At__c,
                Suggested_Category__c,
                Suggestion_Confidence__c,
                Suggestion_Reason__c,
                Suggestion_Status__c,
                Test_Mode__c
            FROM Communication_Log__c
            WHERE Id = :logId
            WITH USER_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw fail('Reply not found, or you do not have access to it.');
        }
        if (rows[0].Direction__c != 'Inbound' || rows[0].Suggested_Category__c == null) {
            throw fail('Only inbound replies have suggestions.');
        }
        return rows[0];
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
