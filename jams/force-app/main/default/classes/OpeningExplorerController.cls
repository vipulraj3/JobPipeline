/**
 * Data access for the jamsOpeningExplorer component.
 * Everything runs in user mode. The only write is a bulk status change on
 * Job_Opening__c; nothing here creates applications or sends email.
 */
public with sharing class OpeningExplorerController {
    @TestVisible
    private static Integer maxRows = 200;
    private static final Integer MAX_IDS = 200;

    public class Row {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String location;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Decimal matchScore;
        @AuraEnabled
        public Decimal experienceMin;
        @AuraEnabled
        public Decimal experienceMax;
        @AuraEnabled
        public Date dateDiscovered;
        @AuraEnabled
        public String jobUrl;

        public Row(Job_Opening__c opening) {
            this.id = opening.Id;
            this.name = opening.Name;
            this.company = opening.Company__r?.Name;
            this.location = opening.Location__c;
            this.source = opening.Source__c;
            this.status = opening.Status__c;
            this.matchScore = opening.Match_Score__c;
            this.experienceMin = opening.Experience_Min__c;
            this.experienceMax = opening.Experience_Max__c;
            this.dateDiscovered = opening.Date_Discovered__c;
            this.jobUrl = opening.Job_URL__c;
        }
    }

    public class Result {
        @AuraEnabled
        public List<Row> rows = new List<Row>();
        @AuraEnabled
        public List<String> statuses = new List<String>();
        @AuraEnabled
        public Boolean truncated = false;
        @AuraEnabled
        public Integer limitUsed = 0;
    }

    public class UpdateResult {
        @AuraEnabled
        public Integer updated = 0;
        @AuraEnabled
        public Integer failed = 0;
        @AuraEnabled
        public String firstError;
    }

    @AuraEnabled
    public static Result getOpenings(String status, String search) {
        Result result = new Result();
        result.statuses = statuses();
        result.limitUsed = maxRows;

        List<String> conditions = new List<String>();
        Map<String, Object> binds = new Map<String, Object>();

        if (String.isNotBlank(status)) {
            conditions.add('Status__c = :status');
            binds.put('status', status);
        }
        if (String.isNotBlank(search)) {
            conditions.add(
                '(Name LIKE :pattern OR Company__r.Name LIKE :pattern OR Location__c LIKE :pattern)'
            );
            binds.put('pattern', '%' + escapeLike(search.trim()) + '%');
        }

        // Only fixed text and an Integer are concatenated; user values travel as binds.
        String soql =
            'SELECT Id, Name, Company__r.Name, Location__c, Source__c, Status__c, ' +
            'Match_Score__c, Experience_Min__c, Experience_Max__c, Date_Discovered__c, Job_URL__c ' +
            'FROM Job_Opening__c';
        if (!conditions.isEmpty()) {
            soql += ' WHERE ' + String.join(conditions, ' AND ');
        }
        soql += ' ORDER BY Date_Discovered__c DESC NULLS LAST, CreatedDate DESC LIMIT ' + (maxRows + 1);

        List<Job_Opening__c> openings = (List<Job_Opening__c>) Database.queryWithBinds(
            soql,
            binds,
            AccessLevel.USER_MODE
        );

        result.truncated = openings.size() > maxRows;
        Integer shown = result.truncated ? maxRows : openings.size();
        for (Integer i = 0; i < shown; i++) {
            result.rows.add(new Row(openings[i]));
        }
        return result;
    }

    @AuraEnabled
    public static UpdateResult setStatus(List<Id> ids, String newStatus) {
        if (ids == null || ids.isEmpty()) {
            throw fail('Select at least one opening.');
        }
        if (ids.size() > MAX_IDS) {
            throw fail('Select at most ' + MAX_IDS + ' openings at a time.');
        }
        if (String.isBlank(newStatus) || !statuses().contains(newStatus)) {
            throw fail('Unknown status: ' + newStatus);
        }

        List<Job_Opening__c> openings = [SELECT Id FROM Job_Opening__c WHERE Id IN :ids WITH USER_MODE];
        for (Job_Opening__c opening : openings) {
            opening.Status__c = newStatus;
        }

        UpdateResult outcome = new UpdateResult();
        List<Database.SaveResult> saves;
        try {
            saves = Database.update(openings, false, AccessLevel.USER_MODE);
        } catch (Exception e) {
            throw fail(e.getMessage());
        }
        for (Database.SaveResult save : saves) {
            if (save.isSuccess()) {
                outcome.updated++;
            } else if (outcome.firstError == null && !save.getErrors().isEmpty()) {
                outcome.firstError = save.getErrors()[0].getMessage();
            }
        }
        // Anything not updated counts as failed, including ids the user cannot see.
        outcome.failed = ids.size() - outcome.updated;
        return outcome;
    }

    private static List<String> statuses() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : Job_Opening__c.Status__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    private static String escapeLike(String text) {
        return text.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_');
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
