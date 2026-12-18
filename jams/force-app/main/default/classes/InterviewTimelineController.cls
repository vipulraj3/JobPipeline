/**
 * Data access for the jamsInterviewTimeline component on the application record page.
 * Everything runs in user mode. Recording an outcome only updates the interview itself;
 * it never sends an email or message.
 */
public with sharing class InterviewTimelineController {
    @TestVisible
    private static Integer maxRows = 50;

    private static final Set<String> OUTCOME_RESULTS = new Set<String>{ 'Positive', 'Negative' };
    private static final Integer NOTES_LIMIT = 5000;

    public class Item {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String round;
        @AuraEnabled
        public String mode;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String result;
        @AuraEnabled
        public Datetime scheduledAt;
        @AuraEnabled
        public String interviewer;
        @AuraEnabled
        public String prepNotes;
        @AuraEnabled
        public String outcomeNotes;
        @AuraEnabled
        public Boolean needsOutcome;

        public Item(Interview__c interview, Datetime now) {
            this.id = interview.Id;
            this.name = interview.Name;
            this.round = interview.Round__c;
            this.mode = interview.Mode__c;
            this.status = interview.Status__c;
            this.result = interview.Result__c;
            this.scheduledAt = interview.Scheduled_At__c;
            this.interviewer = interview.Interviewer_Name__c;
            this.prepNotes = interview.Prep_Notes__c;
            this.outcomeNotes = interview.Outcome_Notes__c;
            this.needsOutcome =
                (interview.Status__c == 'Scheduled' ||
                interview.Status__c == 'Rescheduled') &&
                interview.Scheduled_At__c != null &&
                interview.Scheduled_At__c < now;
        }
    }

    public class Timeline {
        @AuraEnabled
        public List<Item> items = new List<Item>();
        @AuraEnabled
        public Integer completed = 0;
        @AuraEnabled
        public Integer total = 0;
    }

    @AuraEnabled
    public static Timeline getTimeline(Id applicationId) {
        Timeline timeline = new Timeline();
        if (applicationId == null) {
            return timeline;
        }
        Datetime now = System.now();
        Integer rowLimit = maxRows;
        for (Interview__c interview : [
            SELECT
                Id,
                Name,
                Round__c,
                Mode__c,
                Status__c,
                Result__c,
                Scheduled_At__c,
                Interviewer_Name__c,
                Prep_Notes__c,
                Outcome_Notes__c
            FROM Interview__c
            WHERE Job_Application__c = :applicationId
            WITH USER_MODE
            ORDER BY Scheduled_At__c ASC NULLS LAST, CreatedDate ASC
            LIMIT :rowLimit
        ]) {
            timeline.items.add(new Item(interview, now));
            if (interview.Status__c != 'Cancelled') {
                timeline.total++;
                if (interview.Status__c == 'Completed') {
                    timeline.completed++;
                }
            }
        }
        return timeline;
    }

    @AuraEnabled
    public static Item recordOutcome(Id interviewId, String result, String outcomeNotes) {
        if (interviewId == null) {
            throw fail('Choose an interview first.');
        }
        if (String.isBlank(result) || !OUTCOME_RESULTS.contains(result)) {
            throw fail('Choose Positive or Negative.');
        }
        if (outcomeNotes != null && outcomeNotes.length() > NOTES_LIMIT) {
            throw fail('Outcome notes can be up to ' + NOTES_LIMIT + ' characters.');
        }

        List<Interview__c> rows = [
            SELECT Id, Status__c
            FROM Interview__c
            WHERE Id = :interviewId
            WITH USER_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw fail('Interview not found, or you do not have access to it.');
        }
        if (rows[0].Status__c == 'Cancelled') {
            throw fail('A cancelled interview cannot have an outcome.');
        }

        Interview__c change = new Interview__c(
            Id = interviewId,
            Status__c = 'Completed',
            Result__c = result,
            Outcome_Notes__c = outcomeNotes
        );
        try {
            Database.update(new List<Interview__c>{ change }, AccessLevel.USER_MODE);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        } catch (Exception e) {
            throw fail(e.getMessage());
        }

        Interview__c saved = [
            SELECT
                Id,
                Name,
                Round__c,
                Mode__c,
                Status__c,
                Result__c,
                Scheduled_At__c,
                Interviewer_Name__c,
                Prep_Notes__c,
                Outcome_Notes__c
            FROM Interview__c
            WHERE Id = :interviewId
            WITH USER_MODE
            LIMIT 1
        ];
        return new Item(saved, System.now());
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
