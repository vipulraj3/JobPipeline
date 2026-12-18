/**
 * Finds applications whose follow-up is due and prepares a DRAFT follow-up email for each.
 * It never sends anything and never approves anything. A person approves a draft later.
 *
 * An application is due when: its status is Applied or Follow-up Due, "Automated Follow Up Enabled"
 * is ticked, its next follow-up date is today or earlier, and its follow-up count is below the maximum.
 * The count picks the template: 0 uses "Follow-up 1", 1 uses "Follow-up 2".
 *
 * Recruiter rules and placeholders come from EmailComposer, so they are the same as in the preview.
 * Set-based: a fixed number of queries and saves per run, however many applications are due.
 */
public with sharing class FollowUpPlanner {
    public class Summary {
        public Integer due = 0;
        public Integer draftsCreated = 0;
        public Integer draftsRefreshed = 0;
        public Integer skipped = 0;
        public Integer markedFollowUpDue = 0;
        public Integer problems = 0;
    }

    @TestVisible
    private static Integer maxPerRun = 50;

    private static final List<String> TYPES = new List<String>{ 'Follow-up 1', 'Follow-up 2' };

    public static Summary run() {
        Summary summary = new Summary();
        Date today = Date.today();
        Integer maxFollowUps = JamsSettings.maxFollowUps();
        List<String> openStatuses = new List<String>{ 'Applied', 'Follow-up Due' };

        List<Job_Application__c> apps = [
            SELECT
                Id,
                Status__c,
                Follow_Up_Count__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Recruiter__c,
                Recruiter__r.Name,
                Recruiter__r.Email__c,
                Recruiter__r.Email_Verified__c,
                Recruiter__r.Opt_Out__c
            FROM Job_Application__c
            WHERE
                Status__c IN :openStatuses
                AND Automated_Follow_Up_Enabled__c = TRUE
                AND Next_Follow_Up_Date__c <= :today
                AND (Follow_Up_Count__c = NULL
                OR Follow_Up_Count__c < :maxFollowUps)
            WITH USER_MODE
            ORDER BY Next_Follow_Up_Date__c ASC
            LIMIT :maxPerRun
        ];
        summary.due = apps.size();
        if (apps.isEmpty()) {
            return summary;
        }

        Map<String, Email_Template__c> templates = newestActiveTemplates();

        Set<Id> appIds = new Map<Id, Job_Application__c>(apps).keySet();
        Map<String, Communication_Log__c> existing = new Map<String, Communication_Log__c>();
        for (Communication_Log__c log : [
            SELECT Id, Job_Application__c, Type__c, Status__c
            FROM Communication_Log__c
            WHERE
                Job_Application__c IN :appIds
                AND Direction__c = 'Outbound'
                AND Type__c IN :TYPES
                AND Status__c IN ('Draft', 'Approved', 'Sent', 'Needs Review')
            WITH USER_MODE
            ORDER BY CreatedDate DESC
        ]) {
            String key = log.Job_Application__c + '|' + log.Type__c;
            // A Draft only counts if nothing further along exists for the same email.
            Communication_Log__c known = existing.get(key);
            if (known == null || (known.Status__c == 'Draft' && log.Status__c != 'Draft')) {
                existing.put(key, log);
            }
        }

        List<Communication_Log__c> inserts = new List<Communication_Log__c>();
        List<Id> insertApps = new List<Id>();
        List<Communication_Log__c> refreshes = new List<Communication_Log__c>();
        List<Id> refreshApps = new List<Id>();
        Boolean testMode = JamsSettings.testMode();

        for (Job_Application__c app : apps) {
            Integer sentSoFar = app.Follow_Up_Count__c == null ? 0 : app.Follow_Up_Count__c.intValue();
            if (sentSoFar >= TYPES.size()) {
                summary.skipped++;
                continue;
            }
            String type = TYPES[sentSoFar];
            Email_Template__c template = templates.get(type);
            if (template == null || EmailComposer.recruiterProblem(app) != null) {
                summary.skipped++;
                continue;
            }
            String subject;
            String body;
            try {
                Map<String, String> values = EmailComposer.valuesFor(app);
                subject = TemplateRenderer.renderSubject(template.Subject__c, values);
                body = TemplateRenderer.render(template.Body__c, values);
            } catch (TemplateRenderer.TemplateException e) {
                summary.skipped++;
                continue;
            }
            if (subject.length() > 255) {
                summary.skipped++;
                continue;
            }

            Communication_Log__c known = existing.get(app.Id + '|' + type);
            if (known != null && known.Status__c != 'Draft') {
                summary.skipped++; // already approved, sent or waiting for review
            } else if (known != null) {
                // Fresh record with only the changed fields (user-mode update refuses the parent field).
                refreshes.add(
                    new Communication_Log__c(
                        Id = known.Id,
                        Subject__c = subject,
                        Body__c = body,
                        To_Email__c = app.Recruiter__r.Email__c,
                        Test_Mode__c = testMode
                    )
                );
                refreshApps.add(app.Id);
            } else {
                inserts.add(
                    new Communication_Log__c(
                        Job_Application__c = app.Id,
                        Direction__c = 'Outbound',
                        Type__c = type,
                        Status__c = 'Draft',
                        Subject__c = subject,
                        Body__c = body,
                        To_Email__c = app.Recruiter__r.Email__c,
                        Test_Mode__c = testMode,
                        Idempotency_Key__c = 'draft:' + app.Id + ':' + type + ':' + Datetime.now().getTime()
                    )
                );
                insertApps.add(app.Id);
            }
        }

        Set<Id> draftedApps = new Set<Id>();
        if (!inserts.isEmpty()) {
            List<Database.SaveResult> results = Database.insert(inserts, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    summary.draftsCreated++;
                    draftedApps.add(insertApps[i]);
                } else {
                    summary.problems++;
                }
            }
        }
        if (!refreshes.isEmpty()) {
            List<Database.SaveResult> results = Database.update(refreshes, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    summary.draftsRefreshed++;
                    draftedApps.add(refreshApps[i]);
                } else {
                    summary.problems++;
                }
            }
        }

        // Mark the application "Follow-up Due" once its draft is ready. Nothing else about it changes.
        List<Job_Application__c> toMark = new List<Job_Application__c>();
        for (Job_Application__c app : apps) {
            if (draftedApps.contains(app.Id) && app.Status__c == 'Applied') {
                toMark.add(new Job_Application__c(Id = app.Id, Status__c = 'Follow-up Due'));
            }
        }
        if (!toMark.isEmpty()) {
            for (Database.SaveResult result : Database.update(toMark, false, AccessLevel.USER_MODE)) {
                if (result.isSuccess()) {
                    summary.markedFollowUpDue++;
                } else {
                    summary.problems++;
                }
            }
        }
        return summary;
    }

    // One query for all types: newest active template per type.
    private static Map<String, Email_Template__c> newestActiveTemplates() {
        Map<String, Email_Template__c> result = new Map<String, Email_Template__c>();
        for (Email_Template__c template : [
            SELECT Template_Type__c, Subject__c, Body__c
            FROM Email_Template__c
            WHERE Template_Type__c IN :TYPES AND Active__c = TRUE
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Id DESC
        ]) {
            if (!result.containsKey(template.Template_Type__c)) {
                result.put(template.Template_Type__c, template);
            }
        }
        return result;
    }
}
