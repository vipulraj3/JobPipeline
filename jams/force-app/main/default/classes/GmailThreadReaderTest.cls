@IsTest
private class GmailThreadReaderTest {
    private class FakeGmail implements HttpCalloutMock {
        Integer status;
        String body;
        Boolean throwError;
        String lastEndpoint;
        FakeGmail(Integer status, String body, Boolean throwError) {
            this.status = status;
            this.body = body;
            this.throwError = throwError;
        }
        public HttpResponse respond(HttpRequest req) {
            lastEndpoint = req.getEndpoint();
            if (throwError) {
                throw new CalloutException('simulated outage');
            }
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private static final String TWO_MESSAGES =
        '{"id":"t1","messages":[' +
        '{"id":"m1","internalDate":"1700000000000","labelIds":["SENT"],"payload":{"headers":[' +
        '{"name":"From","value":"Vipul Raj <me@example.com>"},{"name":"Subject","value":"Application"},' +
        '{"name":"Message-ID","value":"<a1@jams.local>"}]}},' +
        '{"id":"m2","internalDate":"1700003600000","labelIds":["INBOX","UNREAD"],"payload":{"headers":[' +
        '{"name":"FROM","value":"Asha Rao <Asha@Example.com>"},{"name":"Subject","value":"Re: Application"},' +
        '{"name":"Message-ID","value":"<b2@mail.example.com>"}]}}]}';

    @IsTest
    static void tellsOwnMessagesFromReplies() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(200, TWO_MESSAGES, false));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isTrue(r.ok, 'Error: ' + r.error);
        Assert.areEqual(2, r.messages.size());
        Assert.isTrue(r.messages[0].isFromMe);
        Assert.isFalse(r.messages[1].isFromMe);
        Assert.areEqual('asha@example.com', r.messages[1].fromAddress);
        Assert.areEqual('Re: Application', r.messages[1].subject);
        Assert.areEqual('<b2@mail.example.com>', r.messages[1].rfc822Id);
        Assert.areEqual('m2', r.messages[1].messageId);
        Assert.areEqual(Datetime.newInstance(1700003600000L), r.messages[1].receivedAt);
    }

    @IsTest
    static void requestIsReadOnlyHeadersOnly() {
        FakeGmail fake = new FakeGmail(200, TWO_MESSAGES, false);
        Test.setMock(HttpCalloutMock.class, fake);
        Test.startTest();
        GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isTrue(
            fake.lastEndpoint.startsWith('callout:Gmail_API/gmail/v1/users/me/threads/18c0ffee12345678')
        );
        Assert.isTrue(fake.lastEndpoint.contains('format=metadata'), 'Bodies must not be requested.');
    }

    @IsTest
    static void threadWithoutMessagesIsOkAndEmpty() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(200, '{"id":"t1"}', false));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isTrue(r.ok);
        Assert.areEqual(0, r.messages.size());
    }

    @IsTest
    static void expiredConnectionAsksForReconnect() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(401, '{}', false));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isFalse(r.ok);
        Assert.isTrue(r.needsReconnect);
    }

    @IsTest
    static void missingThreadAndServerErrorsAreReportedPlainly() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(404, '{}', false));
        Test.startTest();
        GmailThreadReader.ReadResult notFound = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();
        Assert.isFalse(notFound.ok);
        Assert.isFalse(notFound.needsReconnect);
        Assert.isTrue(String.valueOf(notFound.error).contains('not found'), 'Error: ' + notFound.error);
    }

    @IsTest
    static void serverErrorIsNotOk() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(500, '{}', false));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isFalse(r.ok);
        Assert.isTrue(String.valueOf(r.error).contains('500'), 'Error: ' + r.error);
    }

    @IsTest
    static void unreadableAnswerIsNotOkAndKeepsNoPartialMessages() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(200, '{"messages":[{"id":"m1"},"oops"]}', false));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isFalse(r.ok);
        Assert.areEqual(0, r.messages.size());
    }

    @IsTest
    static void calloutFailureIsNotOk() {
        Test.setMock(HttpCalloutMock.class, new FakeGmail(200, '{}', true));
        Test.startTest();
        GmailThreadReader.ReadResult r = GmailThreadReader.readThread('18c0ffee12345678');
        Test.stopTest();

        Assert.isFalse(r.ok);
        Assert.isFalse(r.needsReconnect);
    }

    @IsTest
    static void badThreadIdsNeverCallGmail() {
        // No mock is set: a real callout attempt in a test would throw, so these must stop earlier.
        for (String bad : new List<String>{ null, '', '   ', '../profile', 'abc?x=1', 'abc/def', 'a b' }) {
            GmailThreadReader.ReadResult r = GmailThreadReader.readThread(bad);
            Assert.isFalse(r.ok, 'Should refuse: ' + bad);
            Assert.isNotNull(r.error);
        }
    }

    @IsTest
    static void addressExtraction() {
        Assert.areEqual('asha@example.com', GmailThreadReader.addressOnly('Asha Rao <Asha@Example.com>'));
        Assert.areEqual('plain@example.com', GmailThreadReader.addressOnly('  Plain@Example.com '));
        Assert.isNull(GmailThreadReader.addressOnly(null));
    }
}
