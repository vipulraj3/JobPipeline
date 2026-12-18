@IsTest
private class JobDigestTest {
    private static String lastRaw;
    private static Integer sendCalls = 0;

    private class GmailMock implements HttpCalloutMock {
        Integer profileCode;
        Integer sendCode;
        Boolean sendThrows;
        GmailMock(Integer profileCode, Integer sendCode, Boolean sendThrows) {
            this.profileCode = profileCode;
            this.sendCode = sendCode;
            this.sendThrows = sendThrows;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            if (req.getEndpoint().contains('/profile')) {
                res.setStatusCode(profileCode);
                res.setBody('{"emailAddress":"me@example.com"}');
            } else {
                if (sendThrows) {
                    throw new CalloutException('simulated');
                }
                sendCalls++;
                lastRaw = (String) ((Map<String, Object>) JSON.deserializeUntyped(req.getBody())).get('raw');
                res.setStatusCode(sendCode);
                res.setBody('{"id":"m1","threadId":"t1"}');
            }
            return res;
        }
    }

    private static String decodedRaw() {
        String raw = lastRaw.replace('-', '+').replace('_', '/');
        while (Math.mod(raw.length(), 4) != 0) {
            raw += '=';
        }
        return EncodingUtil.base64Decode(raw).toString();
    }

    private static Job_Opening__c opening(String title, Integer score, String status) {
        Company__c company = new Company__c(Name = 'Co ' + title);
        insert company;
        Job_Opening__c o = new Job_Opening__c(
            Name = title,
            Company__c = company.Id,
            Location__c = 'Pune',
            Source__c = 'Remotive',
            Job_URL__c = 'https://example.com/' + title.replace(' ', '-'),
            Match_Score__c = score,
            Status__c = status
        );
        insert o;
        return o;
    }

    @IsTest
    static void buildPicksOnlyQualifyingOpeningsBestFirst() {
        Job_Opening__c low = opening('Low', 59, 'Open');
        Job_Opening__c mid = opening('Mid', 70, 'Verification Pending');
        Job_Opening__c high = opening('High', 95, 'Shortlisted');
        opening('Skipped', 99, 'Skipped');
        opening('Applied', 99, 'Applied');
        Job_Opening__c sent = opening('AlreadySent', 99, 'Open');
        update new Job_Opening__c(Id = sent.Id, Digest_Sent_On__c = Date.today());
        opening('NoScore', null, 'Open');

        JobDigest.Content c = JobDigest.build();

        Assert.areEqual(new List<Id>{ high.Id, mid.Id }, c.openingIds);
        Assert.isTrue(c.subject.startsWith('JAMS: 2 new job matches'), c.subject);
        Assert.isTrue(c.body.indexOf('High') < c.body.indexOf('Mid'), 'Best score first.');
        Assert.isTrue(c.body.contains('Score 95 | Pune | Source: Remotive'), c.body);
        Assert.isTrue(c.body.contains('Job link: https://example.com/High'));
        Assert.isTrue(c.body.contains('/lightning/r/Job_Opening__c/' + high.Id + '/view'));
        Assert.isFalse(c.body.contains('Low'));
        Assert.isTrue(c.body.contains('Nothing was applied for'));
    }

    @IsTest
    static void buildStopsAtTheCap() {
        List<Company__c> companies = new List<Company__c>{ new Company__c(Name = 'Cap Co') };
        insert companies;
        List<Job_Opening__c> many = new List<Job_Opening__c>();
        for (Integer i = 0; i < JobDigest.MAX_JOBS + 3; i++) {
            many.add(
                new Job_Opening__c(
                    Name = 'Role ' + i,
                    Company__c = companies[0].Id,
                    Location__c = 'Pune',
                    Match_Score__c = 80
                )
            );
        }
        insert many;
        Assert.areEqual(JobDigest.MAX_JOBS, JobDigest.build().openingIds.size());
    }

    @IsTest
    static void sendGoesToTheMailboxItselfAndMarksTheOpeningsOnce() {
        Job_Opening__c high = opening('High', 95, 'Open');
        Job_Opening__c ignored = opening('Ignored', 10, 'Open');

        Test.setMock(HttpCalloutMock.class, new GmailMock(200, 200, false));
        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isTrue(s.sent, s.message);
        Assert.areEqual(1, s.jobsIncluded);
        Assert.areEqual(1, sendCalls);
        Assert.isTrue(decodedRaw().contains('To: me@example.com'), decodedRaw());
        Assert.areEqual(
            Date.today(),
            [SELECT Digest_Sent_On__c FROM Job_Opening__c WHERE Id = :high.Id].Digest_Sent_On__c
        );
        Assert.isNull(
            [SELECT Digest_Sent_On__c FROM Job_Opening__c WHERE Id = :ignored.Id].Digest_Sent_On__c
        );
        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Info', entry.Level__c);
        Assert.isTrue(entry.Message__c.startsWith(JobDigest.SENT_PREFIX));
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c], 'No application is touched.');
    }

    @IsTest
    static void aSecondDigestWithinTheWindowIsRefused() {
        opening('High', 95, 'Open');
        insert new Integration_Log__c(
            Source__c = 'Other',
            Level__c = 'Info',
            Message__c = JobDigest.SENT_PREFIX + 'earlier',
            Correlation_Id__c = JobDigest.DONE_KEY
        );

        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.isTrue(s.message.contains('already sent'), s.message);
    }

    @IsTest
    static void nothingQualifyingSendsNothing() {
        opening('Low', 20, 'Open');

        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.isTrue(s.message.contains('No new important jobs'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void gmailNotConnectedSendsNothingAndDoesNotBlockARetry() {
        Job_Opening__c high = opening('High', 95, 'Open');

        Test.setMock(HttpCalloutMock.class, new GmailMock(401, 200, false));
        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.areEqual(0, sendCalls);
        Assert.isNull([SELECT Digest_Sent_On__c FROM Job_Opening__c WHERE Id = :high.Id].Digest_Sent_On__c);
        Assert.isTrue(
            [SELECT Message__c FROM Integration_Log__c].Message__c.startsWith(JobDigest.FAILED_PREFIX)
        );
        Assert.isFalse(JobDigest.sentRecently(), 'A failed attempt must not block the next try.');
    }

    @IsTest
    static void gmailRefusalLeavesOpeningsUnmarked() {
        Job_Opening__c high = opening('High', 95, 'Open');

        Test.setMock(HttpCalloutMock.class, new GmailMock(200, 403, false));
        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.isNull([SELECT Digest_Sent_On__c FROM Job_Opening__c WHERE Id = :high.Id].Digest_Sent_On__c);
        Assert.isTrue(s.message.contains('403'), s.message);
        Assert.isFalse(JobDigest.sentRecently());
    }

    @IsTest
    static void anUnclearResultIsLoggedAndBlocksAnAutomaticResend() {
        Job_Opening__c high = opening('High', 95, 'Open');

        Test.setMock(HttpCalloutMock.class, new GmailMock(200, 500, false));
        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.isNull([SELECT Digest_Sent_On__c FROM Job_Opening__c WHERE Id = :high.Id].Digest_Sent_On__c);
        Assert.isTrue(
            [SELECT Message__c FROM Integration_Log__c].Message__c.startsWith(JobDigest.UNCLEAR_PREFIX)
        );
        Assert.isTrue(
            JobDigest.sentRecently(),
            'Unclear means a person should check Sent before another try.'
        );
    }

    @IsTest
    static void aSendCallThatNeverFinishesIsTreatedAsUnclear() {
        opening('High', 95, 'Open');

        Test.setMock(HttpCalloutMock.class, new GmailMock(200, 200, true));
        Test.startTest();
        JobDigest.Summary s = JobDigest.sendNow();
        Test.stopTest();

        Assert.isFalse(s.sent);
        Assert.isTrue(s.message.contains('result is unknown'), s.message);
        Assert.isTrue(JobDigest.sentRecently());
    }
}
