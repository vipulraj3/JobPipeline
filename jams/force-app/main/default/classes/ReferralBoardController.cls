/**
 * Data access for the jamsReferralBoard component (Kanban view of referrals).
 * Everything runs in user mode, so object and field permissions are enforced.
 * Moving a card only changes Status__c. It never sends an email or message.
 */
public with sharing class ReferralBoardController {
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
        public String relationship;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String jobTitle;
        @AuraEnabled
        public String applicationName;
        @AuraEnabled
        public Date dateAsked;
        @AuraEnabled
        public String notesPreview;

        public Card(Referral__c referral) {
            this.id = referral.Id;
            this.name = referral.Name;
            this.status = referral.Status__c;
            this.relationship = referral.Relationship__c;
            this.company = referral.Company__r?.Name;
            this.jobTitle = referral.Job_Opening__r?.Name;
            this.applicationName = referral.Job_Application__r?.Name;
            this.dateAsked = referral.Date_Asked__c;
            this.notesPreview = String.isBlank(referral.Notes__c) ? null : referral.Notes__c.left(120);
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
        List<Referral__c> rows = [
            SELECT
                Id,
                Name,
                Status__c,
                Relationship__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Job_Application__r.Name,
                Date_Asked__c,
                Notes__c
            FROM Referral__c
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
    public static Card moveCard(Id referralId, String newStatus) {
        if (referralId == null || String.isBlank(newStatus) || !statuses().contains(newStatus)) {
            throw fail('Unknown status: ' + newStatus);
        }

        List<Referral__c> rows = [SELECT Id FROM Referral__c WHERE Id = :referralId WITH USER_MODE LIMIT 1];
        if (rows.isEmpty()) {
            throw fail('Referral not found, or you do not have access to it.');
        }

        rows[0].Status__c = newStatus;
        try {
            Database.update(rows, AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        } catch (Exception e) {
            throw fail(e.getMessage());
        }

        List<Referral__c> saved = [
            SELECT
                Id,
                Name,
                Status__c,
                Relationship__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Job_Application__r.Name,
                Date_Asked__c,
                Notes__c
            FROM Referral__c
            WHERE Id = :referralId
            WITH USER_MODE
            LIMIT 1
        ];
        return new Card(saved[0]);
    }

    // Read from the picklist itself so the board never drifts from the field.
    private static List<String> statuses() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : Referral__c.Status__c.getDescribe().getPicklistValues()) {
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
