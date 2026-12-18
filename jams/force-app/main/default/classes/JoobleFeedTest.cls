@IsTest
private class JoobleFeedTest {
    private static String lastEndpoint;
    private static String lastBody;

    private class FeedMock implements HttpCalloutMock {
        private final Integer status;
        private final String body;
        private final Boolean fail;
        FeedMock(Integer status, String body, Boolean fail) {
            this.status = status;
            this.body = body;
            this.fail = fail;
        }
        public HttpResponse respond(HttpRequest req) {
            lastEndpoint = req.getEndpoint();
            lastBody = req.getBody();
            if (fail) {
                throw new CalloutException('simulated outage test-jooble-key');
            }
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private static void keys() {
        JamsCredentials.testOverride = new JAMS_Credential__c(Jooble_Key__c = 'test-jooble-key');
    }

    private static Map<String, Object> job(
        String title,
        String company,
        String link,
        String place,
        String snippet
    ) {
        return new Map<String, Object>{
            'id' => 1,
            'title' => title,
            'company' => company,
            'link' => link,
            'location' => place,
            'snippet' => snippet,
            'type' => 'Full-time',
            'salary' => '',
            'source' => 'naukri',
            'updated' => '2026-12-16'
        };
    }

    private static String feed(List<Object> jobs) {
        return JSON.serialize(new Map<String, Object>{ 'totalCount' => jobs.size(), 'jobs' => jobs });
    }

    private static String goodFeed() {
        return feed(
            new List<Object>{
                job(
                    '<b>Salesforce</b> Developer',
                    'Infosys Limited',
                    'https://in.jooble.org/desc/1',
                    'Pune, Maharashtra',
                    '&nbsp;Freshers welcome. Apex, LWC, SOQL and Flows.'
                ),
                job(
                    'Salesforce Administrator',
                    'Acme',
                    'https://in.jooble.org/desc/2',
                    'Chennai, Tamil Nadu',
                    'Admin role.'
                ),
                job('Java Developer', 'Third Co', 'https://in.jooble.org/desc/3', 'Pune', 'Pure Java.'),
                job('Salesforce Tester', 'Bad Url Co', 'http://insecure.example.com/x', 'Pune', 'x'),
                job('Salesforce Lead', '', 'https://in.jooble.org/desc/5', 'Pune', 'x')
            }
        );
    }

    @IsTest
    static void parseKeepsOnlyValidSalesforceJobs() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        List<FeedOpeningSaver.Candidate> found = JoobleFeed.parse(goodFeed(), s);

        Assert.areEqual(2, found.size());
        Assert.areEqual(3, s.invalid);
        Assert.areEqual('Salesforce Developer', found[0].title, 'HTML is stripped from titles.');
        Assert.areEqual('Pune', found[0].location);
        Assert.areEqual('Other', found[1].location);
        Assert.areEqual('Freshers welcome. Apex, LWC, SOQL and Flows.', found[0].snippet);
    }

    @IsTest
    static void parseSurvivesBrokenJsonAndStopsAtTheCap() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        Assert.isTrue(JoobleFeed.parse('nope', s).isEmpty());
        Assert.isTrue(JoobleFeed.parse('{"jobs":"x"}', s).isEmpty());
        Assert.isTrue(JoobleFeed.parse('{"jobs":[1,"a"]}', s).isEmpty());
        List<Object> many = new List<Object>();
        for (Integer i = 0; i < JoobleFeed.MAX_JOBS + 5; i++) {
            many.add(job('Salesforce Dev ' + i, 'Co ' + i, 'https://in.jooble.org/d/' + i, 'Pune', 'x'));
        }
        Assert.areEqual(JoobleFeed.MAX_JOBS, JoobleFeed.parse(feed(many), s).size());
    }

    @IsTest
    static void withoutAKeyNothingIsFetchedOrLogged() {
        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('key is not set'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void runSavesScoredCreditedOpeningsAndNeverLogsTheKey() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.isTrue(s.fetched);
        Assert.areEqual(2, s.created, s.message);
        Assert.areEqual('https://in.jooble.org/api/test-jooble-key', lastEndpoint);
        Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(lastBody);
        Assert.areEqual('India', sent.get('location'));

        Job_Opening__c o = [
            SELECT Location__c, Source__c, Status__c, Job_URL__c, Job_Description__c, Match_Score__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Developer'
        ];
        Assert.areEqual('Jooble', o.Source__c);
        Assert.areEqual('Verification Pending', o.Status__c);
        Assert.areEqual('https://in.jooble.org/desc/1', o.Job_URL__c);
        Assert.isTrue(o.Job_Description__c.startsWith('Source: Jooble'), o.Job_Description__c);
        // Infosys 30 + skills 30 + Pune 15 + experience unknown 10 + resume SOQL, Flows 6 + fresher 10 = 101, capped at 100
        Assert.areEqual(100, o.Match_Score__c);

        Job_Opening__c chennai = [
            SELECT Job_Description__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Administrator'
        ];
        Assert.isTrue(
            chennai.Job_Description__c.contains('Location (as listed): Chennai, Tamil Nadu'),
            chennai.Job_Description__c
        );
        for (Integration_Log__c entry : [SELECT Message__c FROM Integration_Log__c]) {
            Assert.isFalse(entry.Message__c.contains('test-jooble-key'), 'The key must never reach a log.');
        }
    }

    @IsTest
    static void alreadyKnownOpeningsAreSkipped() {
        keys();
        Company__c company = new Company__c(Name = 'Infosys Limited');
        insert company;
        insert new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = company.Id,
            Location__c = 'Pune'
        );

        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.areEqual(1, s.duplicates);
        Assert.areEqual(1, s.created);
    }

    @IsTest
    static void aSecondFetchInsideTheWindowIsRefused() {
        keys();
        insert new Integration_Log__c(
            Source__c = 'Other',
            Level__c = 'Info',
            Message__c = JoobleFeed.LOG_PREFIX + 'earlier',
            Correlation_Id__c = JoobleFeed.RUN_KEY
        );

        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('already fetched'), s.message);
    }

    @IsTest
    static void aRefusedKeyIsReportedWithoutEchoingIt() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(403, '', false));
        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('403') && s.message.contains('Check the Jooble key'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Warning', entry.Level__c);
        Assert.isFalse(entry.Message__c.contains('test-jooble-key'));
    }

    @IsTest
    static void aNetworkErrorLogsOnlyTheErrorType() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, '', true));
        Test.startTest();
        FeedOpeningSaver.Summary s = JoobleFeed.run();
        Test.stopTest();

        Assert.isTrue(s.message.contains('Could not reach'));
        Integration_Log__c entry = [SELECT Message__c FROM Integration_Log__c];
        Assert.isTrue(entry.Message__c.contains('CalloutException'));
        Assert.isFalse(entry.Message__c.contains('test-jooble-key'));
    }
}
