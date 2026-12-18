/**
 * Data and actions for the Outreach tab: switches (read-only here, changed in Setup), today's
 * count, hiring manager import, recent outreach emails, run now and scheduling.
 */
public with sharing class OutreachController {
    public class Row {
        @AuraEnabled
        public Id logId;
        @AuraEnabled
        public Id applicationId;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String manager;
        @AuraEnabled
        public String jobTitle;
        @AuraEnabled
        public String type;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String sentTo;
        @AuraEnabled
        public Datetime sentAt;
        @AuraEnabled
        public Boolean trial;
        @AuraEnabled
        public Boolean replied;
    }

    public class Overview {
        @AuraEnabled
        public Boolean automationOn;
        @AuraEnabled
        public Boolean enabled;
        @AuraEnabled
        public Boolean realRecipients;
        @AuraEnabled
        public Boolean scheduled;
        @AuraEnabled
        public Boolean hasTestRecipient;
        @AuraEnabled
        public Integer dailyLimit;
        @AuraEnabled
        public Integer minScore;
        @AuraEnabled
        public Integer followUpDays;
        @AuraEnabled
        public Integer sentToday;
        @AuraEnabled
        public Integer managers;
        @AuraEnabled
        public Integer awaitingReply;
        @AuraEnabled
        public Integer replied;
        @AuraEnabled
        public List<Row> recent = new List<Row>();
    }

    @AuraEnabled
    public static Overview getOverview() {
        Overview o = new Overview();
        o.automationOn = JamsSettings.automationEnabled();
        o.enabled = OutreachConfig.enabled();
        o.realRecipients = OutreachConfig.realRecipients();
        o.scheduled = OutreachScheduler.isScheduled();
        o.hasTestRecipient = OutreachConfig.testRecipient() != null;
        o.dailyLimit = OutreachConfig.dailyLimit();
        o.minScore = OutreachConfig.minScore();
        o.followUpDays = OutreachConfig.followUpDays();
        o.sentToday = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE
                Job_Application__r.Outreach__c = TRUE
                AND Direction__c = 'Outbound'
                AND Status__c = 'Sent'
                AND Sent_At__c = TODAY
            WITH USER_MODE
        ];
        o.managers = [
            SELECT COUNT()
            FROM Recruiter__c
            WHERE Email_Verified__c = TRUE AND Opt_Out__c = FALSE AND Email__c != NULL
            WITH USER_MODE
        ];
        o.awaitingReply = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE
                Outreach__c = TRUE
                AND Status__c IN ('Applied', 'Follow-up Due')
                AND Last_Reply_Date__c = NULL
            WITH USER_MODE
        ];
        o.replied = [
            SELECT COUNT()
            FROM Job_Application__c
            WHERE Outreach__c = TRUE AND Last_Reply_Date__c != NULL
            WITH USER_MODE
        ];
        for (Communication_Log__c l : [
            SELECT
                Id,
                Job_Application__c,
                Job_Application__r.Company__r.Name,
                Job_Application__r.Recruiter__r.Name,
                Job_Application__r.Job_Opening__r.Name,
                Job_Application__r.Last_Reply_Date__c,
                Type__c,
                Status__c,
                To_Email__c,
                Sent_At__c,
                Test_Mode__c,
                CreatedDate
            FROM Communication_Log__c
            WHERE Job_Application__r.Outreach__c = TRUE AND Direction__c = 'Outbound'
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 25
        ]) {
            Row r = new Row();
            r.logId = l.Id;
            r.applicationId = l.Job_Application__c;
            r.company = l.Job_Application__r.Company__r?.Name;
            r.manager = l.Job_Application__r.Recruiter__r?.Name;
            r.jobTitle = l.Job_Application__r.Job_Opening__r?.Name;
            r.type = l.Type__c == OutreachPlanner.FOLLOW_UP ? 'Follow-up' : 'First email';
            r.status = l.Status__c;
            r.sentTo = l.To_Email__c;
            r.sentAt = l.Sent_At__c != null ? l.Sent_At__c : l.CreatedDate;
            r.trial = l.Test_Mode__c == true;
            r.replied = l.Job_Application__r.Last_Reply_Date__c != null;
            o.recent.add(r);
        }
        return o;
    }

    @AuraEnabled
    public static RecruiterCsvImporter.Result importManagers(String csvText) {
        return RecruiterCsvImporter.importCsv(csvText);
    }

    @AuraEnabled
    public static String runNow() {
        return OutreachPlanner.run().message;
    }

    @AuraEnabled
    public static String scheduleNow() {
        return OutreachScheduler.scheduleWeekdays();
    }

    @AuraEnabled
    public static String unscheduleNow() {
        return OutreachScheduler.unschedule();
    }
}
