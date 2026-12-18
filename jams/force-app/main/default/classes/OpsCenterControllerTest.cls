@IsTest
private class OpsCenterControllerTest {
    private class GmailMock implements HttpCalloutMock {
        Integer profileCode = 200;

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            if (req.getEndpoint().endsWith('/users/me/profile')) {
                res.setStatusCode(profileCode);
                res.setBody('{"emailAddress":"me@example.com"}');
                return res;
            }
            res.setStatusCode(200);
            res.setBody('{"id":"gm-1","threadId":"th-1"}');
            return res;
        }
    }

    private static void settings(Boolean testMode, Integer cap) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = false,
            Test_Mode__c = testMode,
            Daily_Send_Cap__c = cap
        );
    }

    private static Job_Application__c makeApplication() {
        Job_Application__c app = new Job_Application__c(Status__c = 'Draft Prepared');
        insert app;
        return app;
    }

    private static Communication_Log__c outbound(Id appId, String status) {
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = appId,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = status,
            Subject__c = 'Application',
            Body__c = 'Hello',
            To_Email__c = 'recruiter@example.com'
        );
        if (status == 'Sent') {
            log.Sent_At__c = Datetime.now();
        }
        insert log;
        return log;
    }

    @IsTest
    static void overviewCountsWhatNeedsAttention() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        outbound(app.Id, 'Draft');
        outbound(app.Id, 'Needs Review');
        outbound(app.Id, 'Failed');
        insert new List<Integration_Log__c>{
            RetryService.failureLog('Other', 'feed failed', RetryService.feedKey('remotive'), 0),
            new Integration_Log__c(Source__c = 'Gmail Sync', Level__c = 'Warning', Message__c = 'slow')
        };

        OpsCenterController.Overview o = OpsCenterController.getOverview();

        Assert.isTrue(o.testMode);
        Assert.isFalse(o.automationEnabled);
        Assert.areEqual(1, o.draftsWaiting);
        Assert.areEqual(1, o.needsReview);
        Assert.areEqual(1, o.failedLast7d);
        Assert.areEqual(1, o.errorsLast24h);
        Assert.areEqual(1, o.warningsLast24h);
        Assert.areEqual(1, o.retriesPending);
        Assert.areEqual(1, o.drafts.size());
        Assert.areEqual('recruiter@example.com', o.drafts[0].recipient);
        Assert.areEqual(2, o.attention.size());
        Assert.areEqual(2, o.issues.size());
        Assert.areEqual(4, o.jobs.size());
    }

    @IsTest
    static void approvingADraftSendsItToTheTestRecipientOnly() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c draft = outbound(app.Id, 'Draft');
        Test.setMock(HttpCalloutMock.class, new GmailMock());

        Test.startTest();
        OpsCenterController.ActionResult result = OpsCenterController.approveAndSendTest(draft.Id);
        Test.stopTest();

        Assert.isTrue(result.ok, result.message);
        Communication_Log__c saved = [
            SELECT Status__c, To_Email__c, Intended_Recipient__c, Test_Mode__c, Gmail_Message_Id__c
            FROM Communication_Log__c
            WHERE Id = :draft.Id
        ];
        Assert.areEqual('Sent', saved.Status__c);
        Assert.areEqual('me@example.com', saved.To_Email__c);
        Assert.areEqual('recruiter@example.com', saved.Intended_Recipient__c);
        Assert.isTrue(saved.Test_Mode__c);
        Assert.areEqual('gm-1', saved.Gmail_Message_Id__c);
    }

    @IsTest
    static void nothingIsApprovedWhenTestModeIsOff() {
        settings(false, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c draft = outbound(app.Id, 'Draft');

        OpsCenterController.ActionResult result = OpsCenterController.approveAndSendTest(draft.Id);

        Assert.isFalse(result.ok);
        Assert.isTrue(result.message.startsWith('Live sending is not enabled'), result.message);
        Assert.areEqual('Draft', [SELECT Status__c FROM Communication_Log__c WHERE Id = :draft.Id].Status__c);
    }

    @IsTest
    static void onlyDraftsCanBeApprovedAndTheCapIsRespected() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c failed = outbound(app.Id, 'Failed');
        Assert.isTrue(OpsCenterController.approveAndSendTest(failed.Id).message.startsWith('Only a Draft'));

        settings(true, 0);
        Communication_Log__c draft = outbound(app.Id, 'Draft');
        OpsCenterController.ActionResult capped = OpsCenterController.approveAndSendTest(draft.Id);
        Assert.isFalse(capped.ok);
        Assert.areEqual('The daily send cap has been reached.', capped.message);
    }

    @IsTest
    static void aDisconnectedMailboxStopsTheApproval() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c draft = outbound(app.Id, 'Draft');
        GmailMock mock = new GmailMock();
        mock.profileCode = 401;
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        OpsCenterController.ActionResult result = OpsCenterController.approveAndSendTest(draft.Id);
        Test.stopTest();

        Assert.isFalse(result.ok);
        Assert.isTrue(result.message.startsWith('Gmail is not connected'), result.message);
        Assert.areEqual('Draft', [SELECT Status__c FROM Communication_Log__c WHERE Id = :draft.Id].Status__c);
    }

    @IsTest
    static void needsReviewCanBeMarkedSentOrFailed() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c first = outbound(app.Id, 'Needs Review');
        Communication_Log__c second = outbound(app.Id, 'Needs Review');

        Assert.isTrue(OpsCenterController.markSent(first.Id).ok);
        Assert.isTrue(OpsCenterController.markFailed(second.Id).ok);

        Communication_Log__c sent = [
            SELECT Status__c, Sent_At__c, Error_Message__c
            FROM Communication_Log__c
            WHERE Id = :first.Id
        ];
        Assert.areEqual('Sent', sent.Status__c);
        Assert.isNotNull(sent.Sent_At__c);
        Assert.isTrue(sent.Error_Message__c.startsWith('Marked Sent by the user'));
        Assert.areEqual(
            'Failed',
            [SELECT Status__c FROM Communication_Log__c WHERE Id = :second.Id].Status__c
        );
    }

    @IsTest
    static void onlyNeedsReviewCanBeResolvedAndInboundIsRefused() {
        settings(true, 20);
        Job_Application__c app = makeApplication();
        Communication_Log__c draft = outbound(app.Id, 'Draft');
        Assert.isFalse(OpsCenterController.markSent(draft.Id).ok);

        Communication_Log__c inbound = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Inbound',
            Type__c = 'Reply',
            Status__c = 'Received'
        );
        insert inbound;
        try {
            OpsCenterController.markFailed(inbound.Id);
            Assert.fail('Expected an error for an inbound message.');
        } catch (AuraHandledException e) {
            Assert.areEqual('Only outbound emails can be approved or resolved.', e.getMessage());
        }
        try {
            OpsCenterController.approveAndSendTest(null);
            Assert.fail('Expected an error for a missing id.');
        } catch (AuraHandledException e) {
            Assert.areEqual('Choose an email first.', e.getMessage());
        }
    }

    @IsTest
    static void runRetriesNowRespectsAutomationOff() {
        settings(true, 20);
        RetryService.RunResult result = OpsCenterController.runRetriesNow();
        Assert.areEqual(0, result.queued);
        Assert.isTrue(result.message.startsWith('Automation is off'));
    }
}
