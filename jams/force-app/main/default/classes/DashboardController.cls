/**
 * Read-only summary for the jamsDashboard component.
 * Every query runs in user mode, so object and field permissions are enforced.
 */
public with sharing class DashboardController {
    @TestVisible
    private static final List<String> PIPELINE = new List<String>{
        'Draft Prepared',
        'Approved to Send',
        'Applied',
        'Follow-up Due',
        'Replied',
        'Interview',
        'Offer',
        'Rejected',
        'Withdrawn',
        'Closed',
        'Needs Review'
    };
    private static final List<String> ACTIVE_STATUSES = new List<String>{ 'Applied', 'Follow-up Due' };

    public class StatusCount {
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Integer total;

        public StatusCount(String status, Integer total) {
            this.status = status;
            this.total = total;
        }
    }

    public class Summary {
        @AuraEnabled
        public Integer pendingVerification = 0;
        @AuraEnabled
        public Integer shortlisted = 0;
        @AuraEnabled
        public Integer draftsToReview = 0;
        @AuraEnabled
        public Integer activeApplications = 0;
        @AuraEnabled
        public Integer followUpsDue = 0;
        @AuraEnabled
        public Integer followUpsThisWeek = 0;
        @AuraEnabled
        public Integer repliesLast7Days = 0;
        @AuraEnabled
        public Boolean automationEnabled = false;
        @AuraEnabled
        public Boolean testMode = true;
        @AuraEnabled
        public List<StatusCount> statusCounts = new List<StatusCount>();
    }

    @AuraEnabled(cacheable=true)
    public static Summary getSummary() {
        Summary summary = new Summary();
        Date today = Date.today();
        Date weekEnd = today.addDays(7);
        Date replySince = today.addDays(-7);

        Map<String, Integer> openingCounts = new Map<String, Integer>();
        for (AggregateResult row : [
            SELECT Status__c st, COUNT(Id) cnt
            FROM Job_Opening__c
            WITH USER_MODE
            GROUP BY Status__c
        ]) {
            openingCounts.put((String) row.get('st'), (Integer) row.get('cnt'));
        }

        Map<String, Integer> applicationCounts = new Map<String, Integer>();
        for (AggregateResult row : [
            SELECT Status__c st, COUNT(Id) cnt
            FROM Job_Application__c
            WITH USER_MODE
            GROUP BY Status__c
        ]) {
            applicationCounts.put((String) row.get('st'), (Integer) row.get('cnt'));
        }

        summary.pendingVerification = countOf(openingCounts, 'Verification Pending');
        summary.shortlisted = countOf(openingCounts, 'Shortlisted');
        summary.draftsToReview = countOf(applicationCounts, 'Draft Prepared');
        for (String status : ACTIVE_STATUSES) {
            summary.activeApplications += countOf(applicationCounts, status);
        }
        for (String status : PIPELINE) {
            summary.statusCounts.add(new StatusCount(status, countOf(applicationCounts, status)));
        }

        summary.followUpsDue = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE
                Status__c IN :ACTIVE_STATUSES
                AND Next_Follow_Up_Date__c != NULL
                AND Next_Follow_Up_Date__c <= :today
            WITH USER_MODE
        ];
        summary.followUpsThisWeek = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE
                Status__c IN :ACTIVE_STATUSES
                AND Next_Follow_Up_Date__c > :today
                AND Next_Follow_Up_Date__c <= :weekEnd
            WITH USER_MODE
        ];
        summary.repliesLast7Days = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE Last_Reply_Date__c >= :replySince
            WITH USER_MODE
        ];

        summary.automationEnabled = JamsSettings.automationEnabled();
        summary.testMode = JamsSettings.testMode();
        return summary;
    }

    private static Integer countOf(Map<String, Integer> counts, String key) {
        return counts.containsKey(key) ? counts.get(key) : 0;
    }
}
