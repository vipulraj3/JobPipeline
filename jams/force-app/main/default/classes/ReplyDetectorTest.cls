@IsTest
private class ReplyDetectorTest {
    private class FakeGmail implements HttpCalloutMock {
        Map<String, Integer> statuses = new Map<String, Integer>();
        Map<String, String> bodies = new Map<String, String>();
        List<String> requested = new List<String>();
        public HttpResponse respond(HttpRequest req) {
            String threadId = req.getEndpoint().substringAfter('/threads/').substringBefore('?');
            requested.add(threadId);
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statuses.containsKey(threadId) ? statuses.get(threadId) : 200);
            res.setBody(bodies.containsKey(threadId) ? bodies.get(threadId) : '{}');
            return res;
        }
    }

    private static String messageJson(String id, Long millis, Boolean mine, String fromAddress) {
        return '{"id":"' +
            id +
            '","internalDate":"' +
            millis +
            '","labelIds":["' +
            (mine ? 'SENT' : 'INBOX') +
            '"],"payload":{"headers":[{"name":"From","value":"Someone <' +
            fromAddress +
            '>"},' +
            '{"name":"Subject","value":"Re: Application"},{"name":"Message-ID","value":"<' +
            id +
            '@x>"}]}}';
    }

    private static String threadJson(List<String> messages) {
        return '{"id":"t","messages":[' + String.join(messages, ',') + ']}';
    }

    private static Integer openingCount = 0;

    private static Job_Application__c makeApplication(String status) {
        openingCount++;
        Company__c company = new Company__c(Name = 'Acme ' + openingCount);
        insert company;
        Job_Opening__c opening = new Job_Opening__c(
            Name = 'Salesforce Developer ' + openingCount,
            Company__c = company.Id,
            Status__c = 'Shortlisted'
        );
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = company.Id,
            Status__c = status,
            // The rule "Applied_Needs_Date" wants a date for every status after Draft Prepared.
            Applied_Date__c = status == 'Draft Prepared' ? null : Date.today()
        );
        insert app;
        return app;
    }

    private static Communication_Log__c makeSentLog(
        Job_Application__c app,
        String threadId,
        Boolean testMode,
        Datetime sentAt
    ) {
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Sent',
            Sent_At__c = sentAt,
            To_Email__c = 'asha@example.com',
            Gmail_Thread_Id__c = threadId,
            Test_Mode__c = testMode,
            Idempotency_Key__c = 'out:' + threadId
        );
        insert log;
        return log;
    }

    private static Long nowMillis() {
        return Datetime.now().getTime();
    }

    private static List<Communication_Log__c> inboundFor(Id appId) {
        return [
            SELECT Id, Status__c, Type__c, Subject__c, Gmail_Message_Id__c, Test_Mode__c
            FROM Communication_Log__c
            WHERE Job_Application__c = :appId AND Direction__c = 'Inbound'
        ];
    }

    private static String statusOf(Id appId) {
        return [SELECT Status__c FROM Job_Application__c WHERE Id = :appId].Status__c;
    }

    @IsTest
    static void realReplyIsSavedAndApplicationMarkedReplied() {
        Job_Application__c app = makeApplication('Applied');
        makeSentLog(app, 'tA1', false, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tA1',
            threadJson(
                new List<String>{
                    messageJson('m1', nowMillis() - 7000000, true, 'me@example.com'),
                    messageJson('m2', nowMillis(), false, 'asha@example.com')
                }
            )
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(1, s.threadsChecked);
        Assert.areEqual(1, s.repliesSaved);
        Assert.areEqual(1, s.applicationsMarkedReplied);
        List<Communication_Log__c> inbound = inboundFor(app.Id);
        Assert.areEqual(1, inbound.size());
        Assert.areEqual('Received', inbound[0].Status__c);
        Assert.areEqual('Reply', inbound[0].Type__c);
        Assert.areEqual('m2', inbound[0].Gmail_Message_Id__c);
        Assert.areEqual('Replied', statusOf(app.Id));
        Job_Application__c after = [
            SELECT Last_Reply_Date__c, Next_Follow_Up_Date__c
            FROM Job_Application__c
            WHERE Id = :app.Id
        ];
        Assert.isNotNull(after.Last_Reply_Date__c);
        Assert.isNull(after.Next_Follow_Up_Date__c, 'Follow-ups must stop after a reply.');
    }

    @IsTest
    static void testModeReplyIsSavedButStatusStaysPut() {
        Job_Application__c app = makeApplication('Applied');
        makeSentLog(app, 'tB1', true, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tB1',
            threadJson(new List<String>{ messageJson('m2', nowMillis(), false, 'asha@example.com') })
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(1, s.repliesSaved);
        Assert.areEqual(0, s.applicationsMarkedReplied);
        Assert.areEqual('Applied', statusOf(app.Id));
        Assert.isTrue(inboundFor(app.Id)[0].Test_Mode__c);
    }

    @IsTest
    static void runningTwiceDoesNotDuplicate() {
        Job_Application__c app = makeApplication('Draft Prepared');
        makeSentLog(app, 'tC1', true, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tC1',
            threadJson(new List<String>{ messageJson('m2', nowMillis(), false, 'asha@example.com') })
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary first = ReplyDetector.run();
        ReplyDetector.Summary second = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(1, first.repliesSaved);
        Assert.areEqual(0, second.repliesSaved);
        Assert.areEqual(1, inboundFor(app.Id).size());
    }

    @IsTest
    static void ownMessagesOnlySavesNothing() {
        Job_Application__c app = makeApplication('Applied');
        makeSentLog(app, 'tD1', false, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tD1',
            threadJson(new List<String>{ messageJson('m1', nowMillis() - 7000000, true, 'me@example.com') })
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(0, s.repliesSaved);
        Assert.areEqual(0, inboundFor(app.Id).size());
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void bouncesAreSkipped() {
        Job_Application__c app = makeApplication('Applied');
        makeSentLog(app, 'tE1', false, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tE1',
            threadJson(
                new List<String>{ messageJson('m2', nowMillis(), false, 'mailer-daemon@googlemail.com') }
            )
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(1, s.bouncesSkipped);
        Assert.areEqual(0, s.repliesSaved);
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void messagesOlderThanOurSendAreIgnored() {
        Job_Application__c app = makeApplication('Applied');
        makeSentLog(app, 'tF1', false, Datetime.now().addHours(-2));
        FakeGmail fake = new FakeGmail();
        fake.bodies.put(
            'tF1',
            threadJson(
                new List<String>{ messageJson('m0', nowMillis() - 36000000, false, 'asha@example.com') }
            )
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(0, s.repliesSaved);
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void expiredConnectionStopsTheRunAndIsRecorded() {
        Job_Application__c appOne = makeApplication('Applied');
        Job_Application__c appTwo = makeApplication('Applied');
        makeSentLog(appOne, 'tG1', false, Datetime.now().addHours(-2));
        makeSentLog(appTwo, 'tG2', false, Datetime.now().addHours(-3));
        FakeGmail fake = new FakeGmail();
        fake.statuses.put('tG1', 401);
        fake.statuses.put('tG2', 401);
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.isTrue(s.needsReconnect);
        Assert.areEqual(1, s.threadsChecked, 'The run must stop at the first expired answer.');
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM Integration_Log__c WHERE Source__c = 'Gmail Sync' AND Level__c = 'Warning']
        );
    }

    @IsTest
    static void otherErrorsAreRecordedAndTheRunContinues() {
        Job_Application__c bad = makeApplication('Applied');
        Job_Application__c good = makeApplication('Applied');
        makeSentLog(bad, 'tH1', false, Datetime.now().addHours(-2));
        makeSentLog(good, 'tH2', false, Datetime.now().addHours(-3));
        FakeGmail fake = new FakeGmail();
        fake.statuses.put('tH1', 500);
        fake.bodies.put(
            'tH2',
            threadJson(new List<String>{ messageJson('m2', nowMillis(), false, 'asha@example.com') })
        );
        Test.setMock(HttpCalloutMock.class, fake);

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(2, s.threadsChecked);
        Assert.areEqual(1, s.problems);
        Assert.areEqual(1, s.repliesSaved);
        Assert.areEqual('Replied', statusOf(good.Id));
        Assert.areEqual('Applied', statusOf(bad.Id));
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Application__c = :bad.Id]);
    }

    @IsTest
    static void alreadyRepliedApplicationsAreNotChecked() {
        Job_Application__c app = makeApplication('Replied');
        makeSentLog(app, 'tI1', false, Datetime.now().addHours(-2));
        // No mock is set: a Gmail call attempt in a test would throw.
        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(0, s.threadsChecked);
    }

    @IsTest
    static void oneRunChecksAtMostTheCap() {
        Job_Application__c appOne = makeApplication('Applied');
        Job_Application__c appTwo = makeApplication('Applied');
        makeSentLog(appOne, 'tJ1', false, Datetime.now().addHours(-2));
        makeSentLog(appTwo, 'tJ2', false, Datetime.now().addHours(-3));
        FakeGmail fake = new FakeGmail();
        Test.setMock(HttpCalloutMock.class, fake);
        ReplyDetector.maxThreadsPerRun = 1;

        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(1, s.threadsChecked);
        Assert.areEqual(1, fake.requested.size());
    }

    @IsTest
    static void nothingToCheckIsQuiet() {
        Test.startTest();
        ReplyDetector.Summary s = ReplyDetector.run();
        Test.stopTest();

        Assert.areEqual(0, s.threadsChecked);
        Assert.areEqual(0, s.repliesSaved);
        Assert.isFalse(s.needsReconnect);
    }
}
