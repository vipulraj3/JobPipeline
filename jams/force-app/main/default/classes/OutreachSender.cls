/**
 * Sends one Approved outreach email through Gmail. Checks the switches again right before sending:
 * if outreach (or automation) was turned off, or real sending was turned off for a real email,
 * the email is marked Failed and nothing is sent. The first email carries the application's resume.
 * The follow-up goes into the same Gmail thread as the first email.
 *
 * Like the test sender, an unclear result (timeout, HTTP 5xx) becomes "Needs Review" and is never
 * retried, so an email cannot go out twice. On success the first email marks the application Applied
 * and sets its follow-up date.
 */
public with sharing class OutreachSender {
    @TestVisible
    private static final String SEND_ENDPOINT = 'callout:Gmail_API/gmail/v1/users/me/messages/send';

    public static void send(Id logId) {
        List<Communication_Log__c> rows = [
            SELECT
                Id,
                Job_Application__c,
                Type__c,
                Status__c,
                Subject__c,
                Body__c,
                To_Email__c,
                Test_Mode__c,
                Job_Application__r.Resume_Version__c,
                Job_Application__r.Outreach__c
            FROM Communication_Log__c
            WHERE Id = :logId
            WITH USER_MODE
        ];
        if (
            rows.isEmpty() ||
            rows[0].Status__c != 'Approved' ||
            rows[0].Job_Application__r.Outreach__c != true
        ) {
            return;
        }
        Communication_Log__c log = rows[0];

        if (!JamsSettings.automationEnabled() || !OutreachConfig.enabled()) {
            finish(
                log,
                'Failed',
                'Outreach was switched off before this email was sent. Nothing was sent.',
                null,
                null,
                null,
                null
            );
            return;
        }
        if (log.Test_Mode__c != true && !OutreachConfig.realRecipients()) {
            finish(
                log,
                'Failed',
                'Sending to real hiring managers was switched off before this email was sent.',
                null,
                null,
                null,
                null
            );
            return;
        }

        String attachmentName;
        Blob attachmentContent;
        String inReplyTo;
        String threadId;
        if (log.Type__c == OutreachPlanner.INITIAL && log.Job_Application__r.Resume_Version__c != null) {
            try {
                ResumeFileService.ResumeFile resume = ResumeFileService.load(
                    log.Job_Application__r.Resume_Version__c
                );
                attachmentName = resume.fileName;
                attachmentContent = resume.content;
            } catch (ResumeFileService.ResumeException e) {
                finish(log, 'Failed', 'Resume problem: ' + e.getMessage(), null, null, null, null);
                return;
            }
        } else if (log.Type__c == OutreachPlanner.FOLLOW_UP) {
            List<Communication_Log__c> first = [
                SELECT Gmail_Thread_Id__c, Rfc822_Message_Id__c
                FROM Communication_Log__c
                WHERE
                    Job_Application__c = :log.Job_Application__c
                    AND Type__c = :OutreachPlanner.INITIAL
                    AND Status__c = 'Sent'
                    AND Direction__c = 'Outbound'
                WITH USER_MODE
                ORDER BY Sent_At__c ASC
                LIMIT 1
            ];
            if (!first.isEmpty()) {
                threadId = first[0].Gmail_Thread_Id__c;
                inReplyTo = first[0].Rfc822_Message_Id__c;
            }
        }

        MimeMessageBuilder.Result mime;
        try {
            mime = MimeMessageBuilder.build(
                log.To_Email__c,
                log.Subject__c,
                log.Body__c,
                inReplyTo,
                inReplyTo,
                attachmentName,
                attachmentContent
            );
        } catch (MimeMessageBuilder.MimeException e) {
            finish(log, 'Failed', e.getMessage(), null, null, null, null);
            return;
        }

        Map<String, String> payload = new Map<String, String>{ 'raw' => mime.raw };
        if (String.isNotBlank(threadId)) {
            payload.put('threadId', threadId);
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint(SEND_ENDPOINT);
        req.setMethod('POST');
        req.setTimeout(20000);
        req.setHeader('Content-Type', 'application/json');
        req.setBody(JSON.serialize(payload));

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
            String newThreadId;
            try {
                Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                gmailId = (String) parsed.get('id');
                newThreadId = (String) parsed.get('threadId');
            } catch (Exception e) {
                // Sent; missing ids only mean the reply check cannot link the thread.
            }
            finish(log, 'Sent', null, gmailId, newThreadId, mime.messageId, code);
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
            status = 'Needs Review';
            errorText =
                'The send finished (' +
                (httpCode == null ? 'no HTTP code' : 'HTTP ' + httpCode) +
                ') but the log could not be updated: ' +
                saved.getErrors()[0].getMessage();
        }

        if (status == 'Sent' && log.Type__c == OutreachPlanner.INITIAL) {
            Date today = Date.today();
            Database.update(
                new Job_Application__c(
                    Id = log.Job_Application__c,
                    Status__c = 'Applied',
                    Applied_Date__c = today,
                    Next_Follow_Up_Date__c = BusinessDayCalculator.addBusinessDays(
                        today,
                        OutreachConfig.followUpDays()
                    )
                ),
                false,
                AccessLevel.USER_MODE
            );
        }

        if (status != 'Sent') {
            Database.insert(
                new Integration_Log__c(
                    Source__c = 'Gmail Send',
                    Level__c = status == 'Failed' ? 'Error' : 'Warning',
                    Message__c = ('Outreach: ' + errorText).left(250),
                    Status_Code__c = httpCode,
                    Application__c = log.Job_Application__c,
                    Correlation_Id__c = String.valueOf(log.Id)
                ),
                false,
                AccessLevel.USER_MODE
            );
        }
    }
}
