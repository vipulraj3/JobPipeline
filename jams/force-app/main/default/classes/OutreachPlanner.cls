/**
 * Hiring manager outreach, run on weekdays by OutreachScheduler (or "Run now" on the Outreach tab).
 *
 * 1. Follow-ups: an outreach application still waiting for a reply (Applied / Follow-up Due, no
 *    reply date) whose follow-up date has come gets ONE follow-up, in the same Gmail thread.
 * 2. New emails: openings found in the last 14 days with Match Score >= the minimum, not yet applied
 *    to, at a company where you have a verified hiring manager who was not emailed by outreach in the
 *    last 30 days. One email per manager and per company per run, with your default resume attached.
 *
 * Guardrails: nothing happens unless Automation Enabled AND Outreach Enabled are on; trial mode
 * (Send To Real Hiring Managers off) sends everything to your test recipient; at most Daily Limit
 * outreach emails a day and never more than the JAMS daily send cap; opted-out managers are never
 * emailed; a reply stops the follow-up (ReplyDetector marks the application Replied).
 *
 * This class only saves records. The emails go out from OutreachSendJob, one per background job.
 */
public with sharing class OutreachPlanner {
    public static final String INITIAL = 'Initial Application';
    public static final String FOLLOW_UP = 'Follow-up 1';
    @TestVisible
    private static final Integer LOOK_BACK_DAYS = 14;
    @TestVisible
    private static final Integer RECONTACT_DAYS = 30;
    private static final List<String> OPEN_OPENINGS = new List<String>{
        'Verification Pending',
        'Open',
        'Shortlisted'
    };
    private static final List<String> WAITING = new List<String>{ 'Applied', 'Follow-up Due' };

    public class Summary {
        @AuraEnabled
        public Integer emailsQueued = 0;
        @AuraEnabled
        public Integer followUpsQueued = 0;
        @AuraEnabled
        public Integer skipped = 0;
        @AuraEnabled
        public String message;
        public List<String> notes = new List<String>();
    }

    public static Summary run() {
        Summary s = new Summary();
        if (!JamsSettings.automationEnabled()) {
            s.message = 'Automation is off, so no outreach was planned.';
            return s;
        }
        if (!OutreachConfig.enabled()) {
            s.message = 'Outreach is off. Turn on "Outreach Enabled" in Setup, Custom Settings, Outreach Setting.';
            return s;
        }
        Boolean real = OutreachConfig.realRecipients();
        String testTo = OutreachConfig.testRecipient();
        if (!real && testTo == null) {
            s.message = 'Trial mode needs a test recipient (JAMS Test Setting). Nothing was planned.';
            log('Warning', s.message);
            return s;
        }

        Integer budget = remainingBudget();
        if (budget <= 0) {
            s.message = 'Today\'s outreach limit is used up. Nothing new was planned.';
            return s;
        }

        List<Communication_Log__c> logs = new List<Communication_Log__c>();
        List<Job_Application__c> followUpMarks = new List<Job_Application__c>();
        planFollowUps(budget, real, testTo, logs, followUpMarks, s);
        Integer left = budget - logs.size();
        if (left > 0) {
            planNew(left, real, testTo, logs, s);
        }

        List<Id> logIds = new List<Id>();
        if (!logs.isEmpty()) {
            List<Database.SaveResult> saved = Database.insert(logs, false, AccessLevel.USER_MODE);
            Set<Id> followedApps = new Set<Id>();
            for (Integer i = 0; i < saved.size(); i++) {
                if (saved[i].isSuccess()) {
                    logIds.add(saved[i].getId());
                    if (logs[i].Type__c == FOLLOW_UP) {
                        s.followUpsQueued++;
                        followedApps.add(logs[i].Job_Application__c);
                    } else {
                        s.emailsQueued++;
                    }
                } else {
                    s.skipped++;
                }
            }
            List<Job_Application__c> marks = new List<Job_Application__c>();
            for (Job_Application__c mark : followUpMarks) {
                if (followedApps.contains(mark.Id)) {
                    marks.add(mark);
                }
            }
            if (!marks.isEmpty()) {
                Database.update(marks, false, AccessLevel.USER_MODE);
            }
        }
        if (!logIds.isEmpty()) {
            System.enqueueJob(new OutreachSendJob(logIds));
        }

        s.message =
            s.emailsQueued +
            ' new email(s) and ' +
            s.followUpsQueued +
            ' follow-up(s) queued' +
            (real ? '.' : ' (trial mode: they go to your test recipient).') +
            (s.notes.isEmpty() ? '' : ' ' + String.join(s.notes, ' '));
        if (s.emailsQueued + s.followUpsQueued > 0 || !s.notes.isEmpty()) {
            log('Info', 'Outreach: ' + s.message);
        }
        return s;
    }

    /** Outreach emails still allowed today: the outreach limit, and never above the JAMS send cap. */
    public static Integer remainingBudget() {
        Integer outreachToday = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE
                Job_Application__r.Outreach__c = TRUE
                AND Direction__c = 'Outbound'
                AND Status__c IN ('Approved', 'Sent', 'Needs Review')
                AND CreatedDate = TODAY
            WITH USER_MODE
        ];
        Datetime since = Datetime.now().addHours(-24);
        Integer anyLast24h = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c IN ('Approved', 'Sent') AND CreatedDate >= :since
            WITH USER_MODE
        ];
        return Math.min(
            OutreachConfig.dailyLimit() - outreachToday,
            JamsSettings.dailySendCap() - anyLast24h
        );
    }

    private static void planFollowUps(
        Integer budget,
        Boolean real,
        String testTo,
        List<Communication_Log__c> logs,
        List<Job_Application__c> marks,
        Summary s
    ) {
        Date today = Date.today();
        Integer rowLimit = budget;
        List<Job_Application__c> apps = [
            SELECT
                Id,
                Company__r.Name,
                Job_Opening__r.Name,
                Recruiter__c,
                Recruiter__r.Name,
                Recruiter__r.Email__c,
                Recruiter__r.Email_Verified__c,
                Recruiter__r.Opt_Out__c
            FROM Job_Application__c
            WHERE
                Outreach__c = TRUE
                AND Status__c IN :WAITING
                AND Last_Reply_Date__c = NULL
                AND Next_Follow_Up_Date__c <= :today
                AND (Follow_Up_Count__c = NULL
                OR Follow_Up_Count__c = 0)
            WITH USER_MODE
            ORDER BY Next_Follow_Up_Date__c ASC
            LIMIT :rowLimit
        ];
        if (apps.isEmpty()) {
            return;
        }
        Email_Template__c template = newestTemplate(FOLLOW_UP);
        if (template == null) {
            s.notes.add('Follow-ups are waiting but there is no active "Follow-up 1" template.');
            return;
        }
        Set<Id> appIds = new Map<Id, Job_Application__c>(apps).keySet();
        Map<Id, Communication_Log__c> initialByApp = new Map<Id, Communication_Log__c>();
        for (Communication_Log__c sent : [
            SELECT Job_Application__c, Subject__c
            FROM Communication_Log__c
            WHERE
                Job_Application__c IN :appIds
                AND Direction__c = 'Outbound'
                AND Type__c = :INITIAL
                AND Status__c = 'Sent'
            WITH USER_MODE
            ORDER BY Sent_At__c ASC
        ]) {
            if (!initialByApp.containsKey(sent.Job_Application__c)) {
                initialByApp.put(sent.Job_Application__c, sent);
            }
        }
        for (Job_Application__c app : apps) {
            Communication_Log__c initial = initialByApp.get(app.Id);
            if (initial == null || EmailComposer.recruiterProblem(app) != null) {
                s.skipped++;
                continue;
            }
            String body;
            try {
                body = TemplateRenderer.render(template.Body__c, EmailComposer.valuesFor(app));
            } catch (TemplateRenderer.TemplateException e) {
                s.skipped++;
                continue;
            }
            String subject = initial.Subject__c == null ? 'Following up' : initial.Subject__c;
            if (!subject.toLowerCase().startsWith('re:')) {
                subject = 'Re: ' + subject;
            }
            logs.add(
                outbound(
                    app.Id,
                    FOLLOW_UP,
                    subject.left(255),
                    body,
                    app.Recruiter__r.Email__c,
                    real,
                    testTo,
                    'outreach:' + app.Id + ':followup1'
                )
            );
            marks.add(
                new Job_Application__c(Id = app.Id, Follow_Up_Count__c = 1, Next_Follow_Up_Date__c = null)
            );
        }
    }

    private static void planNew(
        Integer budget,
        Boolean real,
        String testTo,
        List<Communication_Log__c> logs,
        Summary s
    ) {
        Date since = Date.today().addDays(-LOOK_BACK_DAYS);
        Decimal minScore = OutreachConfig.minScore();
        List<Job_Opening__c> openings = [
            SELECT Id, Company__c, Company__r.Name
            FROM Job_Opening__c
            WHERE
                Status__c IN :OPEN_OPENINGS
                AND Match_Score__c >= :minScore
                AND Date_Discovered__c >= :since
                AND Company__c != NULL
            WITH USER_MODE
            ORDER BY Match_Score__c DESC, CreatedDate DESC
            LIMIT 200
        ];
        if (openings.isEmpty()) {
            return;
        }
        Set<Id> openingIds = new Map<Id, Job_Opening__c>(openings).keySet();
        Set<Id> alreadyApplied = new Set<Id>();
        for (Job_Application__c a : [
            SELECT Job_Opening__c
            FROM Job_Application__c
            WHERE Job_Opening__c IN :openingIds
            WITH USER_MODE
        ]) {
            alreadyApplied.add(a.Job_Opening__c);
        }

        Map<String, List<Recruiter__c>> managersByCompany = new Map<String, List<Recruiter__c>>();
        for (Recruiter__c m : [
            SELECT Id, Company__r.Name
            FROM Recruiter__c
            WHERE Email_Verified__c = TRUE AND Opt_Out__c = FALSE AND Email__c != NULL AND Company__c != NULL
            WITH USER_MODE
            ORDER BY CreatedDate ASC
            LIMIT 2000
        ]) {
            String key = OutreachConfig.normalizeCompany(m.Company__r.Name);
            if (key == '') {
                continue;
            }
            if (!managersByCompany.containsKey(key)) {
                managersByCompany.put(key, new List<Recruiter__c>());
            }
            managersByCompany.get(key).add(m);
        }
        if (managersByCompany.isEmpty()) {
            return;
        }

        Datetime recontactCutoff = Datetime.now().addDays(-RECONTACT_DAYS);
        Set<Id> recentlyContacted = new Set<Id>();
        for (Job_Application__c a : [
            SELECT Recruiter__c
            FROM Job_Application__c
            WHERE Outreach__c = TRUE AND CreatedDate >= :recontactCutoff AND Recruiter__c != NULL
            WITH USER_MODE
        ]) {
            recentlyContacted.add(a.Recruiter__c);
        }

        List<Job_Application__c> picks = new List<Job_Application__c>();
        Set<String> companiesThisRun = new Set<String>();
        Id resumeId;
        Boolean resumeChecked = false;
        for (Job_Opening__c o : openings) {
            if (picks.size() >= budget) {
                break;
            }
            String key = OutreachConfig.normalizeCompany(o.Company__r.Name);
            if (
                alreadyApplied.contains(o.Id) ||
                companiesThisRun.contains(key) ||
                !managersByCompany.containsKey(key)
            ) {
                continue;
            }
            Recruiter__c manager;
            for (Recruiter__c m : managersByCompany.get(key)) {
                if (!recentlyContacted.contains(m.Id)) {
                    manager = m;
                    break;
                }
            }
            if (manager == null) {
                continue;
            }
            if (!resumeChecked) {
                resumeId = defaultResumeId();
                resumeChecked = true;
                if (resumeId == null) {
                    s.notes.add('No default resume with a PDF was found, so no new emails were planned.');
                    return;
                }
            }
            companiesThisRun.add(key);
            recentlyContacted.add(manager.Id);
            picks.add(
                new Job_Application__c(
                    Job_Opening__c = o.Id,
                    Company__c = o.Company__c,
                    Recruiter__c = manager.Id,
                    Channel__c = 'Email',
                    Status__c = 'Draft Prepared',
                    Resume_Version__c = resumeId,
                    Outreach__c = true,
                    Automated_Follow_Up_Enabled__c = false
                )
            );
        }
        if (picks.isEmpty()) {
            return;
        }
        if (newestTemplate(INITIAL) == null) {
            s.notes.add('There is no active "Initial Application" template, so no new emails were planned.');
            return;
        }

        List<Database.SaveResult> saved = Database.insert(picks, false, AccessLevel.USER_MODE);
        List<Job_Application__c> unusable = new List<Job_Application__c>();
        List<Id> newAppIds = new List<Id>();
        for (Integer i = 0; i < saved.size(); i++) {
            if (!saved[i].isSuccess()) {
                s.skipped++;
                continue;
            }
            newAppIds.add(saved[i].getId());
        }

        // One query for every new application instead of two per application inside the loop.
        // At the old shape a full run reached ~80 of the 100 SOQL queries a transaction allows.
        Map<Id, Job_Application__c> loaded = new Map<Id, Job_Application__c>(
            [
                SELECT
                    Id,
                    Resume_Version__c,
                    Company__r.Name,
                    Job_Opening__r.Name,
                    Recruiter__c,
                    Recruiter__r.Name,
                    Recruiter__r.Email__c,
                    Recruiter__r.Email_Verified__c,
                    Recruiter__r.Opt_Out__c
                FROM Job_Application__c
                WHERE Id IN :newAppIds
                WITH USER_MODE
            ]
        );
        Email_Template__c initialTemplate = newestTemplate(INITIAL);
        for (Id appId : newAppIds) {
            Job_Application__c app = loaded.get(appId);
            String subject;
            String body;
            if (app == null || EmailComposer.recruiterProblem(app) != null) {
                s.skipped++;
                unusable.add(new Job_Application__c(Id = appId));
                continue;
            }
            try {
                Map<String, String> values = EmailComposer.valuesFor(app);
                subject = TemplateRenderer.renderSubject(initialTemplate.Subject__c, values);
                body = TemplateRenderer.render(initialTemplate.Body__c, values);
            } catch (TemplateRenderer.TemplateException e) {
                s.skipped++;
                unusable.add(new Job_Application__c(Id = appId));
                continue;
            }
            if (subject.length() > 255) {
                s.skipped++;
                unusable.add(new Job_Application__c(Id = appId));
                continue;
            }
            logs.add(
                outbound(
                    appId,
                    INITIAL,
                    subject,
                    body,
                    app.Recruiter__r.Email__c,
                    real,
                    testTo,
                    'outreach:' + appId + ':initial'
                )
            );
        }
        if (!unusable.isEmpty()) {
            Database.delete(unusable, false, AccessLevel.USER_MODE);
        }
    }

    private static Communication_Log__c outbound(
        Id appId,
        String type,
        String subject,
        String body,
        String managerEmail,
        Boolean real,
        String testTo,
        String key
    ) {
        return new Communication_Log__c(
            Job_Application__c = appId,
            Direction__c = 'Outbound',
            Type__c = type,
            Status__c = 'Approved',
            Subject__c = subject,
            Body__c = body,
            To_Email__c = real ? managerEmail : testTo,
            Intended_Recipient__c = managerEmail,
            Test_Mode__c = !real,
            Idempotency_Key__c = key
        );
    }

    /** The newest default resume that has a usable PDF, or null. */
    /**
     * The newest default resume that has a usable PDF, or null.
     *
     * Checks metadata only. The old form called ResumeFileService.load() in a loop, which pulled
     * up to ten full VersionData blobs into heap just to decide which one to use.
     */
    @TestVisible
    private static Id defaultResumeId() {
        List<Resume_Version__c> defaults = [
            SELECT Id
            FROM Resume_Version__c
            WHERE Is_Default__c = TRUE
            WITH USER_MODE
            ORDER BY LastModifiedDate DESC
            LIMIT 10
        ];
        if (defaults.isEmpty()) {
            return null;
        }
        Set<Id> resumeIds = new Map<Id, Resume_Version__c>(defaults).keySet();
        Map<Id, Id> documentToResume = new Map<Id, Id>();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :resumeIds
            WITH USER_MODE
        ]) {
            documentToResume.put(link.ContentDocumentId, link.LinkedEntityId);
        }
        if (documentToResume.isEmpty()) {
            return null;
        }
        Set<Id> usable = new Set<Id>();
        for (ContentVersion cv : [
            SELECT ContentDocumentId, FileExtension, ContentSize
            FROM ContentVersion
            WHERE ContentDocumentId IN :documentToResume.keySet() AND IsLatest = TRUE
            WITH USER_MODE
        ]) {
            if (
                cv.FileExtension != null &&
                cv.FileExtension.toLowerCase() == 'pdf' &&
                cv.ContentSize != null &&
                cv.ContentSize > 0
            ) {
                usable.add(documentToResume.get(cv.ContentDocumentId));
            }
        }
        for (Resume_Version__c r : defaults) {
            if (usable.contains(r.Id)) {
                return r.Id;
            }
        }
        return null;
    }

    private static Email_Template__c newestTemplate(String type) {
        List<Email_Template__c> found = [
            SELECT Subject__c, Body__c
            FROM Email_Template__c
            WHERE Template_Type__c = :type AND Active__c = TRUE
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Id DESC
            LIMIT 1
        ];
        return found.isEmpty() ? null : found[0];
    }

    private static void log(String level, String message) {
        Database.insert(
            new Integration_Log__c(
                Source__c = 'Gmail Send',
                Level__c = level,
                Message__c = message.left(250)
            ),
            false,
            AccessLevel.USER_MODE
        );
    }
}
