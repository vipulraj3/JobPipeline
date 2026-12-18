/**
 * Backs the JAMS Ops Center page: health at a glance, drafts waiting for approval, emails that
 * need a person to check them, and recent integration problems.
 *
 * Sending stays test-mode only. Approving a draft sends it to the test recipient (the org's JAMS
 * Test Setting, or the connected mailbox itself), never to the recruiter; the recruiter address is
 * kept in Intended Recipient. A "Needs Review" email is never re-sent automatically: the user
 * checks the Gmail Sent folder and marks it Sent or Failed. Runs in user mode.
 */
public with sharing class OpsCenterController {
    @TestVisible
    private static final List<String> JOB_NAMES = new List<String>{
        JobFeedScheduler.JOB_NAME,
        ReplyCheckScheduler.JOB_NAME,
        FollowUpScheduler.JOB_NAME,
        RetryScheduler.JOB_NAME
    };
    private static final Integer LIST_LIMIT = 20;
    @TestVisible
    private static Integer STUCK_APPROVED_MINUTES = 15;

    public class Job {
        @AuraEnabled
        public String name;
        @AuraEnabled
        public Boolean scheduled = false;
        @AuraEnabled
        public Datetime nextRun;
        @AuraEnabled
        public String state;
    }

    public class Draft {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public Id applicationId;
        @AuraEnabled
        public String applicationName;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String type;
        @AuraEnabled
        public String recipient;
        @AuraEnabled
        public String subject;
        @AuraEnabled
        public String bodyPreview;
        @AuraEnabled
        public Datetime createdAt;
    }

    public class Attention {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public Id applicationId;
        @AuraEnabled
        public String applicationName;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String subject;
        @AuraEnabled
        public String error;
        @AuraEnabled
        public Boolean canResolve = false;
        @AuraEnabled
        public Datetime createdAt;
    }

    public class Issue {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public String level;
        @AuraEnabled
        public String message;
        @AuraEnabled
        public Integer retryCount;
        @AuraEnabled
        public Datetime nextRetryAt;
        @AuraEnabled
        public Datetime createdAt;
    }

    public class Overview {
        @AuraEnabled
        public Boolean automationEnabled;
        @AuraEnabled
        public Boolean testMode;
        @AuraEnabled
        public Integer dailySendCap;
        @AuraEnabled
        public Integer sentLast24h = 0;
        @AuraEnabled
        public Integer draftsWaiting = 0;
        @AuraEnabled
        public Integer needsReview = 0;
        // Approved but still unsent after a grace period: the queued job never ran.
        @AuraEnabled
        public Integer stuckApproved = 0;
        @AuraEnabled
        public Integer failedLast7d = 0;
        @AuraEnabled
        public Integer errorsLast24h = 0;
        @AuraEnabled
        public Integer warningsLast24h = 0;
        @AuraEnabled
        public Integer retriesPending = 0;
        @AuraEnabled
        public List<Job> jobs = new List<Job>();
        @AuraEnabled
        public List<Draft> drafts = new List<Draft>();
        @AuraEnabled
        public List<Attention> attention = new List<Attention>();
        @AuraEnabled
        public List<Issue> issues = new List<Issue>();
    }

    public class ActionResult {
        @AuraEnabled
        public Boolean ok = false;
        @AuraEnabled
        public String message;
    }

    @AuraEnabled
    public static Overview getOverview() {
        Overview o = new Overview();
        o.automationEnabled = JamsSettings.automationEnabled();
        o.testMode = JamsSettings.testMode();
        o.dailySendCap = JamsSettings.dailySendCap();

        Datetime now = Datetime.now();
        Datetime dayAgo = now.addHours(-24);
        Datetime weekAgo = now.addDays(-7);
        Datetime monthAgo = now.addDays(-30);
        String retryLike = RetryService.PREFIX + '%';

        o.sentLast24h = sentInLast24h();
        o.draftsWaiting = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c = 'Draft'
            WITH USER_MODE
        ];
        o.needsReview = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c = 'Needs Review'
            WITH USER_MODE
        ];
        // An Approved log is meant to be sent within seconds by a queued job. One still sitting
        // here after the grace period means that job never ran: nothing was sent, nothing was
        // logged, and until now nothing on this page said so.
        Datetime stuckBefore = now.addMinutes(-STUCK_APPROVED_MINUTES);
        o.stuckApproved = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c = 'Approved' AND CreatedDate <= :stuckBefore
            WITH USER_MODE
        ];
        o.failedLast7d = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c = 'Failed' AND CreatedDate >= :weekAgo
            WITH USER_MODE
        ];
        o.errorsLast24h = [
            SELECT COUNT()
            FROM Integration_Log__c
            WHERE Level__c = 'Error' AND CreatedDate >= :dayAgo
            WITH USER_MODE
        ];
        o.warningsLast24h = [
            SELECT COUNT()
            FROM Integration_Log__c
            WHERE Level__c = 'Warning' AND CreatedDate >= :dayAgo
            WITH USER_MODE
        ];
        o.retriesPending = [
            SELECT COUNT()
            FROM Integration_Log__c
            WHERE Next_Retry_At__c != NULL AND Correlation_Id__c LIKE :retryLike
            WITH USER_MODE
        ];

        Map<String, CronTrigger> byName = new Map<String, CronTrigger>();
        for (CronTrigger ct : [
            SELECT CronJobDetail.Name, NextFireTime, State
            FROM CronTrigger
            WHERE CronJobDetail.Name IN :JOB_NAMES
        ]) {
            byName.put(ct.CronJobDetail.Name, ct);
        }
        for (String name : JOB_NAMES) {
            Job job = new Job();
            job.name = name;
            CronTrigger ct = byName.get(name);
            if (ct != null) {
                job.scheduled = true;
                job.nextRun = ct.NextFireTime;
                job.state = ct.State;
            } else {
                job.state = 'Not scheduled';
            }
            o.jobs.add(job);
        }

        for (Communication_Log__c log : [
            SELECT
                Id,
                Job_Application__c,
                Job_Application__r.Name,
                Job_Application__r.Company__r.Name,
                Type__c,
                To_Email__c,
                Subject__c,
                Body__c,
                CreatedDate
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c = 'Draft'
            WITH USER_MODE
            ORDER BY CreatedDate ASC
            LIMIT :LIST_LIMIT
        ]) {
            Draft d = new Draft();
            d.id = log.Id;
            d.applicationId = log.Job_Application__c;
            d.applicationName = log.Job_Application__r?.Name;
            d.company = log.Job_Application__r?.Company__r?.Name;
            d.type = log.Type__c;
            d.recipient = log.To_Email__c;
            d.subject = log.Subject__c;
            d.bodyPreview = log.Body__c == null ? null : log.Body__c.abbreviate(300);
            d.createdAt = log.CreatedDate;
            o.drafts.add(d);
        }

        for (Communication_Log__c log : [
            SELECT
                Id,
                Job_Application__c,
                Job_Application__r.Name,
                Status__c,
                Subject__c,
                Error_Message__c,
                CreatedDate
            FROM Communication_Log__c
            WHERE
                Direction__c = 'Outbound'
                AND (Status__c = 'Needs Review'
                OR (Status__c = 'Approved'
                AND CreatedDate <= :stuckBefore)
                OR (Status__c = 'Failed'
                AND CreatedDate >= :monthAgo))
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT :LIST_LIMIT
        ]) {
            Attention a = new Attention();
            a.id = log.Id;
            a.applicationId = log.Job_Application__c;
            a.applicationName = log.Job_Application__r?.Name;
            a.status = log.Status__c;
            a.subject = log.Subject__c;
            a.error = log.Error_Message__c == null ? null : log.Error_Message__c.abbreviate(300);
            // A stuck Approved email can be resolved the same way: check Gmail, then say.
            a.canResolve = log.Status__c == 'Needs Review' || log.Status__c == 'Approved';
            if (log.Status__c == 'Approved') {
                a.error = 'Approved but never sent: the queued job did not run. Check the Gmail Sent folder, then mark it.';
            }
            a.createdAt = log.CreatedDate;
            o.attention.add(a);
        }

        for (Integration_Log__c log : [
            SELECT Id, Source__c, Level__c, Message__c, Retry_Count__c, Next_Retry_At__c, CreatedDate
            FROM Integration_Log__c
            WHERE Level__c IN ('Warning', 'Error') AND CreatedDate >= :weekAgo
            WITH USER_MODE
            ORDER BY CreatedDate DESC
            LIMIT 15
        ]) {
            Issue i = new Issue();
            i.id = log.Id;
            i.source = log.Source__c;
            i.level = log.Level__c;
            i.message = log.Message__c;
            i.retryCount = log.Retry_Count__c == null ? null : log.Retry_Count__c.intValue();
            i.nextRetryAt = log.Next_Retry_At__c;
            i.createdAt = log.CreatedDate;
            o.issues.add(i);
        }
        return o;
    }

    /**
     * Approves one draft and sends it as a test email. Order matters: every check and the Gmail
     * status call happen before anything is saved, because Salesforce refuses a callout after DML.
     */
    @AuraEnabled
    public static ActionResult approveAndSendTest(Id logId) {
        ActionResult result = new ActionResult();
        if (!JamsSettings.testMode()) {
            result.message = 'Live sending is not enabled. Only test-mode sends are supported.';
            return result;
        }
        Communication_Log__c draft = loadOutbound(logId);
        if (draft.Status__c != 'Draft') {
            result.message = 'Only a Draft can be approved. This email is ' + draft.Status__c + '.';
            return result;
        }
        if (String.isBlank(draft.Subject__c) || String.isBlank(draft.Body__c)) {
            result.message = 'The draft needs a subject and a body before it can be sent.';
            return result;
        }
        if (sentInLast24h() >= JamsSettings.dailySendCap()) {
            result.message = 'The daily send cap has been reached.';
            return result;
        }

        GmailConnection.Status mailbox = GmailConnection.getStatus();
        if (!mailbox.connected || String.isBlank(mailbox.email)) {
            result.message = 'Gmail is not connected: ' + mailbox.message;
            return result;
        }
        String recipient = testRecipient(mailbox.email);

        // Re-read under a lock and re-check the status. Without this the only thing stopping a
        // second approval of the same draft (two tabs, a stale page, a direct Apex call) was the
        // browser's disabled button, and two queued SendJobs can both see 'Approved' and both send.
        // loadOutbound() already proved this user can see the record in user mode; FOR UPDATE
        // only takes the row lock.
        Communication_Log__c locked = [
            SELECT Id, Status__c
            FROM Communication_Log__c
            WHERE Id = :draft.Id
            FOR UPDATE
        ];
        if (locked.Status__c != 'Draft') {
            result.message = 'This draft was already approved. Nothing new was sent.';
            return result;
        }

        Communication_Log__c change = new Communication_Log__c(
            Id = draft.Id,
            Status__c = 'Approved',
            Test_Mode__c = true,
            Intended_Recipient__c = draft.To_Email__c,
            To_Email__c = recipient
        );
        Database.SaveResult saved = Database.update(change, false, AccessLevel.USER_MODE);
        if (!saved.isSuccess()) {
            result.message = 'Could not approve the draft: ' + saved.getErrors()[0].getMessage();
            return result;
        }
        System.enqueueJob(new GmailSender.SendJob(draft.Id));
        result.ok = true;
        result.message = 'Approved. Test email queued to ' + recipient + '. The recruiter gets nothing.';
        return result;
    }

    /** The user found the email in the Gmail Sent folder. */
    @AuraEnabled
    public static ActionResult markSent(Id logId) {
        return resolve(logId, 'Sent', 'Marked Sent by the user after checking the Gmail Sent folder.');
    }

    /** The user did not find the email in the Gmail Sent folder. A new draft can now be made. */
    @AuraEnabled
    public static ActionResult markFailed(Id logId) {
        return resolve(logId, 'Failed', 'Marked Failed by the user: not found in the Gmail Sent folder.');
    }

    @AuraEnabled
    public static RetryService.RunResult runRetriesNow() {
        return RetryService.runDue();
    }

    private static ActionResult resolve(Id logId, String status, String note) {
        ActionResult result = new ActionResult();
        Communication_Log__c log = loadOutbound(logId);
        Boolean stuck =
            log.Status__c == 'Approved' &&
            log.CreatedDate <= Datetime.now().addMinutes(-STUCK_APPROVED_MINUTES);
        if (log.Status__c != 'Needs Review' && !stuck) {
            result.message =
                'Only an email that Needs Review, or one stuck as Approved, can be resolved here. This one is ' +
                log.Status__c +
                '.';
            return result;
        }
        Communication_Log__c change = new Communication_Log__c(
            Id = log.Id,
            Status__c = status,
            Error_Message__c = (note +
                (log.Error_Message__c == null ? '' : ' Earlier: ' + log.Error_Message__c))
                .abbreviate(4000)
        );
        if (status == 'Sent' && log.Sent_At__c == null) {
            change.Sent_At__c = Datetime.now();
        }
        Database.SaveResult saved = Database.update(change, false, AccessLevel.USER_MODE);
        if (!saved.isSuccess()) {
            result.message = 'Could not update the email: ' + saved.getErrors()[0].getMessage();
            return result;
        }
        result.ok = true;
        result.message = 'Marked ' + status + '.';
        return result;
    }

    private static Integer sentInLast24h() {
        Datetime since = Datetime.now().addHours(-24);
        return [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c IN ('Approved', 'Sent') AND CreatedDate >= :since
            WITH USER_MODE
        ];
    }

    private static String testRecipient(String mailboxEmail) {
        String configured = JAMS_Test_Setting__c.getOrgDefaults()?.Test_Recipient__c;
        return String.isBlank(configured) ? mailboxEmail : configured.trim();
    }

    private static Communication_Log__c loadOutbound(Id logId) {
        if (logId == null) {
            throw fail('Choose an email first.');
        }
        List<Communication_Log__c> rows = [
            SELECT
                Id,
                Direction__c,
                Status__c,
                Subject__c,
                Body__c,
                To_Email__c,
                Sent_At__c,
                Error_Message__c,
                CreatedDate
            FROM Communication_Log__c
            WHERE Id = :logId
            WITH USER_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw fail('Email not found, or you do not have access to it.');
        }
        if (rows[0].Direction__c != 'Outbound') {
            throw fail('Only outbound emails can be approved or resolved.');
        }
        return rows[0];
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
