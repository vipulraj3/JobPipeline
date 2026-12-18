/**
 * Test-mode Gmail sending. Phase 11 supports test sends only:
 *   - every message goes to the test recipient set in the org (JAMS Test Setting), or to the
 *     connected mailbox itself when none is set, and never to a recruiter;
 *   - it refuses when test mode is off, Gmail is not connected, or the daily cap is reached;
 *   - one idempotency key can only ever produce one send.
 *
 * If the application has a Resume Version, its PDF is attached (see ResumeFileService).
 * A resume that is linked but unusable stops the send with a clear message.
 *
 * Flow: requestTestSend() checks everything, asks Gmail who the connected mailbox is,
 * saves a Communication Log (Approved) and queues SendJob. SendJob makes the single send
 * call and then records the outcome. An unclear outcome (timeout, HTTP 5xx) becomes
 * "Needs Review" and is never retried automatically, so a message cannot go out twice.
 * No tokens are read or logged anywhere.
 */
public with sharing class GmailSender {
    @TestVisible
    private static final String SEND_ENDPOINT = 'callout:Gmail_API/gmail/v1/users/me/messages/send';

    public class RequestResult {
        @AuraEnabled
        public Boolean queued = false;
        @AuraEnabled
        public Boolean duplicate = false;
        @AuraEnabled
        public String message;
        @AuraEnabled
        public Id logId;
    }

    @AuraEnabled
    public static RequestResult requestTestSend(
        Id applicationId,
        String subject,
        String body,
        String idempotencyKey
    ) {
        RequestResult result = new RequestResult();
        if (applicationId == null || String.isBlank(idempotencyKey)) {
            return refuse(result, 'An application and an idempotency key are required.');
        }
        if (!JamsSettings.testMode()) {
            return refuse(result, 'Live sending is not enabled. Only test-mode sends are supported.');
        }
        try {
            MimeMessageBuilder.build('check@example.com', subject, body, null, null);
        } catch (MimeMessageBuilder.MimeException e) {
            return refuse(result, e.getMessage());
        }

        List<Job_Application__c> applications = [
            SELECT Resume_Version__c
            FROM Job_Application__c
            WHERE Id = :applicationId
            WITH USER_MODE
        ];
        if (applications.isEmpty()) {
            return refuse(result, 'The application was not found.');
        }
        if (applications[0].Resume_Version__c != null) {
            try {
                ResumeFileService.load(applications[0].Resume_Version__c);
            } catch (ResumeFileService.ResumeException e) {
                return refuse(result, 'Resume problem: ' + e.getMessage());
            }
        }

        List<Communication_Log__c> existing = [
            SELECT Id
            FROM Communication_Log__c
            WHERE Idempotency_Key__c = :idempotencyKey
            WITH USER_MODE
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return duplicate(result, existing[0].Id);
        }

        Datetime since = Datetime.now().addHours(-24);
        Integer recent = [
            SELECT COUNT()
            FROM Communication_Log__c
            WHERE Direction__c = 'Outbound' AND Status__c IN ('Approved', 'Sent') AND CreatedDate >= :since
            WITH USER_MODE
        ];
        if (recent >= JamsSettings.dailySendCap()) {
            return refuse(result, 'The daily send cap has been reached.');
        }

        // Ask Gmail who the connected mailbox is. This callout must happen before any DML.
        GmailConnection.Status mailbox = GmailConnection.getStatus();
        if (!mailbox.connected || String.isBlank(mailbox.email)) {
            return refuse(result, 'Gmail is not connected: ' + mailbox.message);
        }

        String recipient = testRecipient(mailbox.email);
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = applicationId,
            Direction__c = 'Outbound',
            Type__c = 'Note',
            Status__c = 'Approved',
            Subject__c = subject,
            Body__c = body,
            To_Email__c = recipient,
            Test_Mode__c = true,
            Idempotency_Key__c = idempotencyKey
        );
        Database.SaveResult saved = Database.insert(log, false, AccessLevel.USER_MODE);
        if (!saved.isSuccess()) {
            Database.Error err = saved.getErrors()[0];
            if (err.getStatusCode() == StatusCode.DUPLICATE_VALUE) {
                List<Communication_Log__c> winner = [
                    SELECT Id
                    FROM Communication_Log__c
                    WHERE Idempotency_Key__c = :idempotencyKey
                    WITH USER_MODE
                    LIMIT 1
                ];
                return duplicate(result, winner.isEmpty() ? null : winner[0].Id);
            }
            return refuse(result, 'Could not save the send request: ' + err.getMessage());
        }

        System.enqueueJob(new SendJob(log.Id));
        result.queued = true;
        result.logId = log.Id;
        result.message = 'Test message queued to ' + recipient + '.';
        return result;
    }

    // The org's test recipient if one is set, otherwise the connected mailbox itself.
    private static String testRecipient(String mailboxEmail) {
        String configured = JAMS_Test_Setting__c.getOrgDefaults()?.Test_Recipient__c;
        return String.isBlank(configured) ? mailboxEmail : configured.trim();
    }

    public class SendJob implements Queueable, Database.AllowsCallouts {
        private Id logId;

        public SendJob(Id logId) {
            this.logId = logId;
        }

        public void execute(QueueableContext context) {
            GmailSender.sendNow(logId);
        }
    }

    @TestVisible
    private static void sendNow(Id logId) {
        List<Communication_Log__c> rows = [
            SELECT Id, Job_Application__c, Status__c, Subject__c, Body__c, To_Email__c, Test_Mode__c
            FROM Communication_Log__c
            WHERE Id = :logId
            WITH USER_MODE
        ];
        // Only an Approved log is ever sent, and it is sent once.
        if (rows.isEmpty() || rows[0].Status__c != 'Approved') {
            return;
        }
        Communication_Log__c log = rows[0];

        if (!JamsSettings.testMode() || log.Test_Mode__c != true) {
            finish(log, 'Failed', 'Refused: not a test-mode send.', null, null, null, null);
            return;
        }

        String attachmentName;
        Blob attachmentContent;
        List<Job_Application__c> applications = [
            SELECT Resume_Version__c
            FROM Job_Application__c
            WHERE Id = :log.Job_Application__c
            WITH USER_MODE
        ];
        if (!applications.isEmpty() && applications[0].Resume_Version__c != null) {
            try {
                ResumeFileService.ResumeFile resume = ResumeFileService.load(
                    applications[0].Resume_Version__c
                );
                attachmentName = resume.fileName;
                attachmentContent = resume.content;
            } catch (ResumeFileService.ResumeException e) {
                finish(log, 'Failed', 'Resume problem: ' + e.getMessage(), null, null, null, null);
                return;
            }
        }

        MimeMessageBuilder.Result mime;
        try {
            mime = MimeMessageBuilder.build(
                log.To_Email__c,
                log.Subject__c,
                log.Body__c,
                null,
                null,
                attachmentName,
                attachmentContent
            );
        } catch (MimeMessageBuilder.MimeException e) {
            finish(log, 'Failed', e.getMessage(), null, null, null, null);
            return;
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(SEND_ENDPOINT);
        req.setMethod('POST');
        req.setTimeout(20000);
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(new Map<String, String>{ 'raw' => mime.raw }));

        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (CalloutException e) {
            finish(
                log,
                'Needs Review',
                'The send call did not finish, so the result is unknown. Check the Gmail Sent folder before trying again.',
                null,
                null,
                mime.messageId,
                null
            );
            return;
        }

        Integer code = res.getStatusCode();
        if (code == 200) {
            String gmailId;
            String threadId;
            try {
                Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                gmailId = (String) parsed.get('id');
                threadId = (String) parsed.get('threadId');
            } catch (Exception e) {
                // The message was sent; missing ids only means we cannot link the thread yet.
            }
            finish(log, 'Sent', null, gmailId, threadId, mime.messageId, code);
        } else if (code >= 500 || code == 408) {
            finish(
                log,
                'Needs Review',
                'Gmail answered HTTP ' +
                    code +
                    ', so the result is unknown. Check the Gmail Sent folder before trying again.',
                null,
                null,
                mime.messageId,
                code
            );
        } else {
            finish(
                log,
                'Failed',
                'Gmail refused the message (HTTP ' + code + ').',
                null,
                null,
                mime.messageId,
                code
            );
        }
    }

    private static void finish(
        Communication_Log__c log,
        String status,
        String errorText,
        String gmailId,
        String threadId,
        String rfcId,
        Integer httpCode
    ) {
        // Update a fresh record that carries only what changed. The queried copy also holds the
        // Job Application link, which is not editable after creation and is refused in user mode.
        Communication_Log__c change = new Communication_Log__c(
            Id = log.Id,
            Status__c = status,
            Error_Message__c = errorText == null ? null : errorText.abbreviate(4000)
        );
        if (status == 'Sent') {
            change.Sent_At__c = Datetime.now();
        }
        if (gmailId != null) {
            change.Gmail_Message_Id__c = gmailId;
        }
        if (threadId != null) {
            change.Gmail_Thread_Id__c = threadId;
        }
        if (rfcId != null) {
            change.Rfc822_Message_Id__c = rfcId;
        }
        Database.SaveResult saved = Database.update(change, false, AccessLevel.USER_MODE);
        if (!saved.isSuccess()) {
            // The mail may already be sent, so never hide this. Leave a visible trail.
            status = 'Needs Review';
            errorText =
                'The send finished (' +
                (httpCode == null ? 'no HTTP code' : 'HTTP ' + httpCode) +
                ') but the log could not be updated: ' +
                saved.getErrors()[0].getMessage();
        }

        if (status != 'Sent') {
            Integration_Log__c entry = new Integration_Log__c(
                Source__c = 'Gmail Send',
                Level__c = status == 'Failed' ? 'Error' : 'Warning',
                Message__c = errorText,
                Status_Code__c = httpCode,
                Application__c = log.Job_Application__c,
                Correlation_Id__c = String.valueOf(log.Id)
            );
            Database.insert(entry, false, AccessLevel.USER_MODE);
        }
    }

    private static RequestResult refuse(RequestResult result, String message) {
        result.message = message;
        return result;
    }

    private static RequestResult duplicate(RequestResult result, Id existingLogId) {
        result.duplicate = true;
        result.logId = existingLogId;
        result.message = 'This send was already requested. Nothing new was sent.';
        return result;
    }
}
