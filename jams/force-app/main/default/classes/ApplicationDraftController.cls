/**
 * Creates draft applications from shortlisted openings.
 * A draft is only a record with Status = Draft Prepared. It sends nothing and
 * sets no follow-up dates. Runs in user mode; the unique Duplicate_Key__c on
 * Job_Application__c stays as a second line of defence against duplicates.
 */
public with sharing class ApplicationDraftController {
    private static final Integer MAX_IDS = 200;
    private static final String ELIGIBLE_STATUS = 'Shortlisted';

    public class DraftResult {
        @AuraEnabled
        public Integer created = 0;
        @AuraEnabled
        public Integer alreadyHadApplication = 0;
        @AuraEnabled
        public Integer notShortlisted = 0;
        @AuraEnabled
        public Integer failed = 0;
        @AuraEnabled
        public String firstError;
    }

    @AuraEnabled
    public static DraftResult createDrafts(List<Id> openingIds) {
        if (openingIds == null || openingIds.isEmpty()) {
            throw fail('Select at least one opening.');
        }
        Set<Id> requested = new Set<Id>(openingIds);
        if (requested.size() > MAX_IDS) {
            throw fail('Select at most ' + MAX_IDS + ' openings at a time.');
        }

        DraftResult outcome = new DraftResult();

        List<Job_Opening__c> openings = [
            SELECT Id, Company__c, Recruiter__c, Status__c
            FROM Job_Opening__c
            WHERE Id IN :requested
            WITH USER_MODE
        ];
        // Ids the user cannot see are reported as failed, not silently dropped.
        outcome.failed = requested.size() - openings.size();

        Set<Id> withApplication = new Set<Id>();
        for (Job_Application__c existing : [
            SELECT Job_Opening__c
            FROM Job_Application__c
            WHERE Job_Opening__c IN :requested
            WITH USER_MODE
        ]) {
            withApplication.add(existing.Job_Opening__c);
        }

        Id resumeId = defaultResumeId();
        List<Job_Application__c> drafts = new List<Job_Application__c>();
        for (Job_Opening__c opening : openings) {
            if (opening.Status__c != ELIGIBLE_STATUS) {
                outcome.notShortlisted++;
            } else if (withApplication.contains(opening.Id)) {
                outcome.alreadyHadApplication++;
            } else {
                drafts.add(
                    new Job_Application__c(
                        Job_Opening__c = opening.Id,
                        Company__c = opening.Company__c,
                        Recruiter__c = opening.Recruiter__c,
                        Resume_Version__c = resumeId,
                        Status__c = 'Draft Prepared'
                    )
                );
            }
        }

        if (!drafts.isEmpty()) {
            List<Database.SaveResult> saves;
            try {
                saves = Database.insert(drafts, false, AccessLevel.USER_MODE);
            } catch (Exception e) {
                throw fail(e.getMessage());
            }
            for (Database.SaveResult save : saves) {
                if (save.isSuccess()) {
                    outcome.created++;
                } else {
                    outcome.failed++;
                    if (outcome.firstError == null && !save.getErrors().isEmpty()) {
                        outcome.firstError = save.getErrors()[0].getMessage();
                    }
                }
            }
        }
        return outcome;
    }

    // The resume marked as default, if there is exactly one to choose from.
    private static Id defaultResumeId() {
        List<Resume_Version__c> defaults = [
            SELECT Id
            FROM Resume_Version__c
            WHERE Is_Default__c = TRUE
            WITH USER_MODE
            LIMIT 2
        ];
        return defaults.size() == 1 ? defaults[0].Id : null;
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
