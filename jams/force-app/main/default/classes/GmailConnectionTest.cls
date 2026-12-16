@IsTest
private class GmailConnectionTest {

    private class Mock implements HttpCalloutMock {
        private Integer code;
        private String body;
        private Boolean fail;

        Mock(Integer code, String body, Boolean fail) {
            this.code = code;
            this.body = body;
            this.fail = fail;
        }

        public HttpResponse respond(HttpRequest req) {
            Assert.areEqual(GmailConnection.PROFILE_ENDPOINT, req.getEndpoint());
            Assert.areEqual('GET', req.getMethod());
            if (fail) {
                throw new CalloutException('simulated');
            }
            HttpResponse res = new HttpResponse();
            res.setStatusCode(code);
            res.setBody(body);
            return res;
        }
    }

    @IsTest
    static void connectedShowsEmail() {
        Test.setMock(HttpCalloutMock.class, new Mock(200, '{"emailAddress":"me@example.com"}', false));
        Test.startTest();
        GmailConnection.Status s = GmailConnection.getStatus();
        Test.stopTest();
        Assert.isTrue(s.connected);
        Assert.areEqual('me@example.com', s.email);
    }

    @IsTest
    static void unreadableBodyStillConnected() {
        Test.setMock(HttpCalloutMock.class, new Mock(200, 'not json', false));
        GmailConnection.Status s = GmailConnection.getStatus();
        Assert.isTrue(s.connected);
        Assert.isNull(s.email);
    }

    @IsTest
    static void unauthorizedNeedsReconnect() {
        Test.setMock(HttpCalloutMock.class, new Mock(401, '{}', false));
        GmailConnection.Status s = GmailConnection.getStatus();
        Assert.isFalse(s.connected);
        Assert.isTrue(s.message.contains('Reconnect'));
    }

    @IsTest
    static void serverErrorIsNotConnected() {
        Test.setMock(HttpCalloutMock.class, new Mock(500, '{}', false));
        GmailConnection.Status s = GmailConnection.getStatus();
        Assert.isFalse(s.connected);
        Assert.isTrue(s.message.contains('500'));
    }

    @IsTest
    static void calloutFailureIsNotConnected() {
        Test.setMock(HttpCalloutMock.class, new Mock(0, '', true));
        GmailConnection.Status s = GmailConnection.getStatus();
        Assert.isFalse(s.connected);
        Assert.isNotNull(s.message);
    }

    @IsTest
    static void isConnectedMatchesStatus() {
        Test.setMock(HttpCalloutMock.class, new Mock(200, '{}', false));
        Assert.isTrue(GmailConnection.isConnected());
        Test.setMock(HttpCalloutMock.class, new Mock(401, '{}', false));
        Assert.isFalse(GmailConnection.isConnected());
    }
}
