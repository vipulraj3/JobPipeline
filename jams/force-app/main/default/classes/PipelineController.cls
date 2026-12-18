/**
 * Data access for the jamsPipelineBoard component (Kanban view of applications).
 * Everything runs in user mode, so object and field permissions are enforced.
 * Moving a card only changes Status__c. It never sends an email: the existing
 * ApplicationLifecycle trigger logic fills the follow-up dates.
 */
public with sharing class PipelineController {
    @TestVisible
    private static Integer maxCards = 200;

    public class Card {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String jobTitle;
        @AuraEnabled
        public String channel;
        @AuraEnabled
        public Date appliedDate;
        @AuraEnabled
        public Date nextFollowUpDate;

        public Card(Job_Application__c application) {
            this.id = application.Id;
            this.name = application.Name;
            this.status = application.Status__c;
            this.company = application.Company__r?.Name;
            this.jobTitle = application.Job_Opening__r?.Name;
            this.channel = application.Channel__c;
            this.appliedDate = application.Applied_Date__c;
            this.nextFollowUpDate = application.Next_Follow_Up_Date__c;
        }
    }

    public class Board {
        @AuraEnabled
        public List<String> statuses = new List<String>();
        @AuraEnabled
        public List<Card> cards = new List<Card>();
        @AuraEnabled
        public Boolean truncated = false;
        @AuraEnabled
        public Integer limitUsed = 0;
    }

    @AuraEnabled
    public static Board getBoard() {
        Board board = new Board();
        board.statuses = statuses();
        board.limitUsed = maxCards;

        Integer queryLimit = maxCards + 1;
        List<Job_Application__c> rows = [
            SELECT
                Id,
                Name,
                Status__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Channel__c,
                Applied_Date__c,
                Next_Follow_Up_Date__c
            FROM Job_Application__c
            WITH USER_MODE
            ORDER BY LastModifiedDate DESC
            LIMIT :queryLimit
        ];

        board.truncated = rows.size() > maxCards;
        Integer shown = board.truncated ? maxCards : rows.size();
        for (Integer i = 0; i < shown; i++) {
            board.cards.add(new Card(rows[i]));
        }
        return board;
    }

    @AuraEnabled
    public static Card moveCard(Id applicationId, String newStatus) {
        if (applicationId == null || String.isBlank(newStatus) || !statuses().contains(newStatus)) {
            throw fail('Unknown status: ' + newStatus);
        }

        List<Job_Application__c> rows = [
            SELECT Id
            FROM Job_Application__c
            WHERE Id = :applicationId
            WITH USER_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw fail('Application not found, or you do not have access to it.');
        }

        rows[0].Status__c = newStatus;
        try {
            Database.update(rows, AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        } catch (Exception e) {
            throw fail(e.getMessage());
        }

        List<Job_Application__c> saved = [
            SELECT
                Id,
                Name,
                Status__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Channel__c,
                Applied_Date__c,
                Next_Follow_Up_Date__c
            FROM Job_Application__c
            WHERE Id = :applicationId
            WITH USER_MODE
            LIMIT 1
        ];
        return new Card(saved[0]);
    }

    // Read from the picklist itself so the board never drifts from the field.
    private static List<String> statuses() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : Job_Application__c.Status__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
