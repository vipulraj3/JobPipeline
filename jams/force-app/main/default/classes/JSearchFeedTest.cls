@IsTest
private class JSearchFeedTest {
    private static String lastEndpoint;
    private static String lastKeyHeader;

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
            lastKeyHeader = req.getHeader('x-api-key');
            if (fail) {
                throw new CalloutException('simulated outage test-jsearch-key');
            }
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private static void keys() {
        JamsCredentials.testOverride = new JAMS_Credential__c(JSearch_Key__c = 'test-jsearch-key');
    }

    private static Map<String, Object> job(
        String title,
        String company,
        String apply,
        String city,
        Boolean remote,
        String text
    ) {
        return new Map<String, Object>{
            'job_id' => title,
            'job_title' => title,
            'employer_name' => company,
            'job_apply_link' => apply,
            'job_google_link' => 'https://www.google.com/search?q=' + EncodingUtil.urlEncode(title, 'UTF-8'),
            'job_city' => city,
            'job_state' => null,
            'job_country' => 'IN',
            'job_is_remote' => remote,
            'job_description' => text,
            'job_employment_type' => 'Full-time'
        };
    }

    private static String feed(List<Object> jobs) {
        return JSON.serialize(
            new Map<String, Object>{ 'status' => 'OK', 'request_id' => 'r1', 'data' => jobs }
        );
    }

    private static String goodFeed() {
        Map<String, Object> pune = job(
            'Salesforce Developer',
            'Infosys Limited',
            'https://careers.infosys.com/job/1',
            'Pune',
            false,
            'Apex, LWC, triggers, REST APIs and Git. 0-1 years.'
        );
        pune.put('required_experience_years', 0);
        Map<String, Object> remote = job(
            'Junior SFDC Developer',
            'Acme',
            'http://not-secure.example.com/apply',
            null,
            true,
            'Remote role.'
        );
        Map<String, Object> cpq = job(
            'Salesforce CPQ Developer',
            'Gamma',
            'https://gamma.example.com/j/3',
            'Hyderabad',
            false,
            'Salesforce CPQ and MuleSoft experience required.'
        );
        cpq.put('required_experience_years', new Map<String, Object>{ 'min' => 4 });
        return feed(
            new List<Object>{
                pune,
                remote,
                cpq,
                job('Java Developer', 'Third Co', 'https://third.example.com/1', 'Pune', false, 'Pure Java.'),
                job('Salesforce Lead', null, 'https://x.example.com/5', 'Pune', false, 'x')
            }
        );
    }

    @IsTest
    static void parseKeepsValidJobsUsesTheGoogleLinkAsFallbackAndReadsYears() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        List<FeedOpeningSaver.Candidate> found = JSearchFeed.parse(goodFeed(), s);

        Assert.areEqual(3, found.size());
        Assert.areEqual(2, s.invalid);
        Assert.areEqual('Pune', found[0].location);
        Assert.areEqual(0, found[0].experienceMin.intValue());
        Assert.areEqual('Remote', found[1].location);
        Assert.isTrue(found[1].url.startsWith('https://www.google.com/'), found[1].url);
        Assert.areEqual(4, found[2].experienceMin.intValue());
    }

    @IsTest
    static void yearsAreReadFromNumbersTextAndObjects() {
        Assert.areEqual(2, JSearchFeed.years(2).intValue());
        Assert.areEqual('1.5', String.valueOf(JSearchFeed.years(1.5)));
        Assert.areEqual(3, JSearchFeed.years('3+ years').intValue());
        Assert.areEqual(1, JSearchFeed.years(new Map<String, Object>{ 'minimum' => 1 }).intValue());
        Assert.isNull(JSearchFeed.years('none'));
        Assert.isNull(JSearchFeed.years(null));
        Assert.isNull(JSearchFeed.years(true));
    }

    @IsTest
    static void parseSurvivesBrokenJsonAndOtherShapes() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        Assert.isTrue(JSearchFeed.parse('nope', s).isEmpty());
        Assert.isTrue(JSearchFeed.parse('[1]', s).isEmpty());
        Assert.isTrue(JSearchFeed.parse('{"data":"x"}', s).isEmpty());
        Assert.isTrue(JSearchFeed.parse('{"data":[1,"a"]}', s).isEmpty());
        String nested = JSON.serialize(
            new Map<String, Object>{
                'data' => new Map<String, Object>{
                    'jobs' => new List<Object>{
                        job('Salesforce Admin', 'Acme', 'https://a.example.com/1', 'Noida', false, 'x')
                    }
                }
            }
        );
        Assert.areEqual(1, JSearchFeed.parse(nested, s).size());
        List<Object> many = new List<Object>();
        for (Integer i = 0; i < JSearchFeed.MAX_JOBS + 5; i++) {
            many.add(job('Salesforce Dev ' + i, 'Co ' + i, 'https://a.example.com/' + i, 'Pune', false, 'x'));
        }
        Assert.areEqual(JSearchFeed.MAX_JOBS, JSearchFeed.parse(feed(many), s).size());
    }

    @IsTest
    static void withoutAKeyNothingIsFetchedOrLogged() {
        JSearchFeed.credentialMissingOverride = true;
        Test.startTest();
        FeedOpeningSaver.Summary s = JSearchFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('key is not set'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
        JSearchFeed.credentialMissingOverride = false;
    }

    @IsTest
    static void runSavesScoredOpeningsAndKeepsTheKeyInTheHeaderOnly() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        FeedOpeningSaver.Summary s = JSearchFeed.run();
        Test.stopTest();

        Assert.isTrue(s.fetched);
        Assert.areEqual(3, s.created, s.message);
        // The key is no longer in Apex at all: the platform resolves this merge field from the
        // JAMS_JSearch external credential at callout time.
        Assert.areEqual('{!$Credential.JAMS_JSearch.ApiKey}', lastKeyHeader);
        Assert.isFalse(lastKeyHeader.contains('test-jsearch-key'), 'Apex must not hold the key.');
        Assert.isFalse(lastEndpoint.contains('test-jsearch-key'), 'The key never goes in the URL.');
        Assert.isTrue(lastEndpoint.startsWith('callout:JAMS_JSearch/jsearch/search-v2?query='), lastEndpoint);
        Assert.isTrue(lastEndpoint.contains('country=in'), lastEndpoint);

        Job_Opening__c pune = [
            SELECT Source__c, Status__c, Experience_Min__c, Match_Score__c, Job_Description__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Developer'
        ];
        Assert.areEqual('JSearch', pune.Source__c);
        Assert.areEqual('Verification Pending', pune.Status__c);
        Assert.areEqual(0, pune.Experience_Min__c.intValue());
        Assert.isTrue(pune.Job_Description__c.startsWith('Source: JSearch'), pune.Job_Description__c);
        Assert.areEqual(
            100,
            pune.Match_Score__c,
            'Infosys, Salesforce, 0 years, Pune, resume skills and fresher wording'
        );

        Job_Opening__c cpq = [
            SELECT Match_Score__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce CPQ Developer'
        ];
        Assert.areEqual(
            32,
            cpq.Match_Score__c,
            'skills 30 + Hyderabad 12 - CPQ and MuleSoft 10; 4 years earns no fresher points'
        );

        for (Integration_Log__c entry : [SELECT Message__c FROM Integration_Log__c]) {
            Assert.isFalse(entry.Message__c.contains('test-jsearch-key'), 'The key must never reach a log.');
        }
    }

    @IsTest
    static void aSecondFetchInsideTheWindowIsRefused() {
        keys();
        insert new Integration_Log__c(
            Source__c = 'Other',
            Level__c = 'Info',
            Message__c = JSearchFeed.LOG_PREFIX + 'earlier',
            Correlation_Id__c = JSearchFeed.RUN_KEY
        );

        Test.startTest();
        FeedOpeningSaver.Summary s = JSearchFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('already fetched'), s.message);
    }

    @IsTest
    static void refusedKeysAndUsedUpQuotaAreExplained() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(429, '', false));
        Test.startTest();
        FeedOpeningSaver.Summary s = JSearchFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('429') && s.message.contains('monthly request limit'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Warning', entry.Level__c);
        Assert.isFalse(entry.Message__c.contains('test-jsearch-key'));
    }

    @IsTest
    static void aNetworkErrorLogsOnlyTheErrorType() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, '', true));
        Test.startTest();
        FeedOpeningSaver.Summary s = JSearchFeed.run();
        Test.stopTest();

        Assert.isTrue(s.message.contains('Could not reach'));
        Integration_Log__c entry = [SELECT Message__c FROM Integration_Log__c];
        Assert.isTrue(entry.Message__c.contains('CalloutException'));
        Assert.isFalse(entry.Message__c.contains('test-jsearch-key'));
    }
}
