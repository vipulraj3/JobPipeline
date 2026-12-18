/**
 * Read-only data for the upcoming-interviews panel and its summary tiles.
 * Everything runs in user mode. It never changes data and never sends email.
 */
public with sharing class InterviewPanelController {
    @TestVisible
    private static Integer maxRows = 50;

    public class Item {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public Id applicationId;
        @AuraEnabled
        public String applicationName;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String jobTitle;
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
        public String prepPreview;
        @AuraEnabled
        public Boolean needsOutcome;

        public Item(Interview__c interview, Datetime now) {
            this.id = interview.Id;
            this.name = interview.Name;
            this.applicationId = interview.Job_Application__c;
            this.applicationName = interview.Job_Application__r?.Name;
            this.company = interview.Job_Application__r?.Company__r?.Name;
            this.jobTitle = interview.Job_Application__r?.Job_Opening__r?.Name;
            this.round = interview.Round__c;
            this.mode = interview.Mode__c;
            this.status = interview.Status__c;
            this.result = interview.Result__c;
            this.scheduledAt = interview.Scheduled_At__c;
            this.interviewer = interview.Interviewer_Name__c;
            this.prepPreview = String.isBlank(interview.Prep_Notes__c)
                ? null
                : interview.Prep_Notes__c.left(140);
            this.needsOutcome =
                interview.Status__c == 'Scheduled' &&
                interview.Scheduled_At__c != null &&
                interview.Scheduled_At__c < now;
        }
    }

    public class RoundCount {
        @AuraEnabled
        public String round;
        @AuraEnabled
        public Integer total;
    }

    public class Summary {
        @AuraEnabled
        public Integer interviewsThisWeek = 0;
        @AuraEnabled
        public Integer awaitingOutcome = 0;
        @AuraEnabled
        public Integer referralsOpen = 0;
        @AuraEnabled
        public Integer offers = 0;
        @AuraEnabled
        public List<RoundCount> rounds = new List<RoundCount>();
    }

    @AuraEnabled
    public static List<Item> getUpcoming() {
        Datetime now = System.now();
        Integer rowLimit = maxRows;
        List<Item> items = new List<Item>();
        for (Interview__c interview : [
            SELECT
                Id,
                Name,
                Job_Application__c,
                Job_Application__r.Name,
                Job_Application__r.Company__r.Name,
                Job_Application__r.Job_Opening__r.Name,
                Round__c,
                Mode__c,
                Status__c,
                Result__c,
                Scheduled_At__c,
                Interviewer_Name__c,
                Prep_Notes__c
            FROM Interview__c
            WHERE Status__c = 'Scheduled'
            WITH USER_MODE
            ORDER BY Scheduled_At__c ASC NULLS LAST
            LIMIT :rowLimit
        ]) {
            items.add(new Item(interview, now));
        }
        return items;
    }

    @AuraEnabled
    public static Summary getSummary() {
        Datetime now = System.now();
        Datetime weekAhead = now.addDays(7);
        Summary summary = new Summary();

        summary.interviewsThisWeek = [
            SELECT COUNT()
            FROM Interview__c
            WHERE Status__c = 'Scheduled' AND Scheduled_At__c >= :now AND Scheduled_At__c <= :weekAhead
            WITH USER_MODE
        ];
        summary.awaitingOutcome = [
            SELECT COUNT()
            FROM Interview__c
            WHERE Status__c = 'Scheduled' AND Scheduled_At__c < :now
            WITH USER_MODE
        ];
        summary.referralsOpen = [
            SELECT COUNT()
            FROM Referral__c
            WHERE Status__c IN ('Asked', 'Agreed', 'Submitted')
            WITH USER_MODE
        ];
        summary.offers = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE Status__c = 'Offer'
            WITH USER_MODE
        ];

        for (AggregateResult row : [
            SELECT Round__c roundName, COUNT(Id) total
            FROM Interview__c
            WHERE Status__c != 'Cancelled' AND Round__c != NULL
            WITH USER_MODE
            GROUP BY Round__c
        ]) {
            RoundCount count = new RoundCount();
            count.round = (String) row.get('roundName');
            count.total = (Integer) row.get('total');
            summary.rounds.add(count);
        }
        return summary;
    }
}
