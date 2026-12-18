@IsTest
private class GmailSenderTest {
    private static Integer sendCalls = 0;
    private static String lastSendBody;

    private class GmailMock implements HttpCalloutMock {
        Integer profileCode = 200;
        Integer sendCode = 200;
        Boolean sendThrows = false;

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            if (req.getEndpoint().endsWith('/users/me/profile')) {
                res.setStatusCode(profileCode);
                res.setBody('{"emailAddress":"me@example.com"}');
                return res;
            }
            Assert.isTrue(req.getEndpoint().endsWith('/users/me/messages/send'));
            Assert.areEqual('POST', req.getMethod());
            Assert.isTrue(req.getBody().contains('"raw"'));
            sendCalls++;
            lastSendBody = req.getBody();
            if (sendThrows) {
                throw new CalloutException('simulated');
            }
            res.setStatusCode(sendCode);
            res.setBody('{"id":"msg1","threadId":"thr1"}');
            return res;
        }
    }

    private static void settings(Boolean testMode, Integer cap) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Test_Mode__c = testMode,
            Automation_Enabled__c = false,
            Daily_Send_Cap__c = cap
        );
    }

    private static Job_Application__c makeApplication() {
        Company__c company = new Company__c(Name = 'Mail Co');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(Name = 'Mail Recruiter', Company__c = company.Id);
        insert recruiter;
        Job_Opening__c opening = new Job_Opening__c(
            Name = 'Mail Role',
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = 'Shortlisted'
        );
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = company.Id,
            Status__c = 'Draft Prepared'
        );
        insert app;
        return app;
    }

    @IsTest
    static void testSendIsSentToTheConnectedMailbox() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        GmailSender.RequestResult r = GmailSender.requestTestSend(
            app.Id,
            'Test subject',
            'Test body',
            'key-1'
        );
        Test.stopTest();

        Assert.isTrue(r.queued);
        Communication_Log__c log = [
            SELECT
                Status__c,
                To_Email__c,
                Test_Mode__c,
                Gmail_Message_Id__c,
                Gmail_Thread_Id__c,
                Rfc822_Message_Id__c,
                Sent_At__c,
                Direction__c
            FROM Communication_Log__c
        ];
        Assert.areEqual('Sent', log.Status__c);
        Assert.areEqual('me@example.com', log.To_Email__c);
        Assert.isTrue(log.Test_Mode__c);
        Assert.areEqual('Outbound', log.Direction__c);
        Assert.areEqual('msg1', log.Gmail_Message_Id__c);
        Assert.areEqual('thr1', log.Gmail_Thread_Id__c);
        Assert.isNotNull(log.Rfc822_Message_Id__c);
        Assert.isNotNull(log.Sent_At__c);
        Assert.areEqual(1, sendCalls);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void sameKeyNeverSendsTwice() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        GmailSender.RequestResult first = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'same-key');
        GmailSender.RequestResult second = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'same-key');
        Test.stopTest();

        Assert.isTrue(first.queued);
        Assert.isFalse(second.queued);
        Assert.isTrue(second.duplicate);
        Assert.areEqual(1, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(1, sendCalls);
    }

    @IsTest
    static void refusedWhenTestModeIsOff() {
        settings(false, 20);
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');

        Assert.isFalse(r.queued);
        Assert.isTrue(r.message.contains('not enabled'));
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(0, sendCalls);
    }

    @IsTest
    static void refusedWhenGmailIsNotConnected() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        GmailMock mock = new GmailMock();
        mock.profileCode = 401;
        Test.setMock(HttpCalloutMock.class, mock);

        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');

        Assert.isFalse(r.queued);
        Assert.isTrue(r.message.contains('not connected'));
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(0, sendCalls);
    }

    @IsTest
    static void refusedWhenContentIsInvalid() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, '', 'Body', 'k');

        Assert.isFalse(r.queued);
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(0, sendCalls);
    }

    @IsTest
    static void refusedWhenDailyCapReached() {
        settings(true, 1);
        Job_Application__c app = makeApplication();
        insert new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Status__c = 'Sent',
            Idempotency_Key__c = 'earlier',
            Sent_At__c = Datetime.now(),
            To_Email__c = 'me@example.com'
        );
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');

        Assert.isFalse(r.queued);
        Assert.isTrue(r.message.contains('cap'));
        Assert.areEqual(1, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(0, sendCalls);
    }

    @IsTest
    static void clearRefusalIsFailedAndLogged() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        GmailMock mock = new GmailMock();
        mock.sendCode = 400;
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Assert.areEqual('Failed', [SELECT Status__c FROM Communication_Log__c].Status__c);
        Integration_Log__c entry = [SELECT Level__c, Source__c, Status_Code__c FROM Integration_Log__c];
        Assert.areEqual('Error', entry.Level__c);
        Assert.areEqual('Gmail Send', entry.Source__c);
        Assert.areEqual(400, entry.Status_Code__c);
    }

    @IsTest
    static void serverErrorNeedsReviewAndIsNotRetried() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        GmailMock mock = new GmailMock();
        mock.sendCode = 503;
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Communication_Log__c log = [SELECT Id, Status__c FROM Communication_Log__c];
        Assert.areEqual('Needs Review', log.Status__c);
        Assert.areEqual('Warning', [SELECT Level__c FROM Integration_Log__c].Level__c);
        Assert.areEqual(1, sendCalls);

        // Running the job again must not send again.
        GmailSender.sendNow(log.Id);
        Assert.areEqual(1, sendCalls);
    }

    @IsTest
    static void timeoutNeedsReview() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        GmailMock mock = new GmailMock();
        mock.sendThrows = true;
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Assert.areEqual('Needs Review', [SELECT Status__c FROM Communication_Log__c].Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void sendNowIgnoresLogsThatAreNotApproved() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Status__c = 'Sent',
            Subject__c = 'S',
            Body__c = 'B',
            To_Email__c = 'me@example.com',
            Test_Mode__c = true,
            Idempotency_Key__c = 'done',
            Sent_At__c = Datetime.now()
        );
        insert log;
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        GmailSender.sendNow(log.Id);

        Assert.areEqual(0, sendCalls);
    }

    @IsTest
    static void usesTheConfiguredTestRecipient() {
        settings(true, 20);
        insert new JAMS_Test_Setting__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Test_Recipient__c = 'tester@example.com'
        );
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Assert.isTrue(r.queued);
        Assert.isTrue(r.message.contains('tester@example.com'));
        Communication_Log__c log = [SELECT Status__c, To_Email__c FROM Communication_Log__c];
        Assert.areEqual('tester@example.com', log.To_Email__c);
        Assert.areEqual('Sent', log.Status__c);
    }

    private static String sentMessage() {
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(lastSendBody);
        String b64 = ((String) payload.get('raw')).replace('-', '+').replace('_', '/');
        while (Math.mod(b64.length(), 4) != 0) {
            b64 += '=';
        }
        return EncodingUtil.base64Decode(b64).toString();
    }

    private static Job_Application__c makeApplicationWithResume(Boolean withFile) {
        Job_Application__c app = makeApplication();
        Resume_Version__c resume = new Resume_Version__c(Name = 'Send CV');
        insert resume;
        if (withFile) {
            ContentVersion version = new ContentVersion(
                Title = 'Send CV',
                PathOnClient = 'Send CV.pdf',
                VersionData = Blob.valueOf('%PDF-1.4 resume')
            );
            insert version;
            Id documentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id]
            .ContentDocumentId;
            insert new ContentDocumentLink(
                LinkedEntityId = resume.Id,
                ContentDocumentId = documentId,
                ShareType = 'V'
            );
        }
        app.Resume_Version__c = resume.Id;
        update app;
        return app;
    }

    @IsTest
    static void attachesTheApplicationsResume() {
        settings(true, 20);
        Job_Application__c app = makeApplicationWithResume(true);
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Assert.areEqual('Sent', [SELECT Status__c FROM Communication_Log__c].Status__c);
        String msg = sentMessage();
        Assert.isTrue(msg.contains('Content-Type: multipart/mixed'));
        Assert.isTrue(msg.contains('Content-Disposition: attachment; filename="Send CV.pdf"'));
    }

    @IsTest
    static void sendsWithoutAttachmentWhenNoResumeIsLinked() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');
        Test.stopTest();

        Assert.areEqual('Sent', [SELECT Status__c FROM Communication_Log__c].Status__c);
        Assert.isFalse(sentMessage().contains('multipart'));
    }

    @IsTest
    static void refusedWhenLinkedResumeHasNoFile() {
        settings(true, 20);
        Job_Application__c app = makeApplicationWithResume(false);
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        GmailSender.RequestResult r = GmailSender.requestTestSend(app.Id, 'Subject', 'Body', 'k');

        Assert.isFalse(r.queued);
        Assert.isTrue(r.message.contains('Resume problem'));
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c]);
        Assert.areEqual(0, sendCalls);
    }
}
