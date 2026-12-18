@IsTest
private class AdzunaFeedTest {
    private static String lastUrl;

    private class FeedMock implements HttpCalloutMock {
        Integer status;
        String body;
        Boolean fail;
        FeedMock(Integer status, String body, Boolean fail) {
            this.status = status;
            this.body = body;
            this.fail = fail;
        }
        public HttpResponse respond(HttpRequest req) {
            if (fail) {
                throw new CalloutException('simulated');
            }
            lastUrl = req.getEndpoint();
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private static void keys() {
        JamsCredentials.testOverride = new JAMS_Credential__c(
            Adzuna_App_Id__c = 'test-id',
            Adzuna_App_Key__c = 'test-key-9999'
        );
    }

    private static String job(
        String title,
        String company,
        String url,
        String place,
        List<String> area,
        String snippet
    ) {
        return JSON.serialize(
            new Map<String, Object>{
                'id' => title,
                'title' => title,
                'redirect_url' => url,
                'description' => snippet,
                'contract_time' => 'full_time',
                'company' => new Map<String, Object>{ 'display_name' => company },
                'location' => new Map<String, Object>{ 'display_name' => place, 'area' => area }
            }
        );
    }

    private static String feed(List<String> jobs) {
        return '{"__CLASS__":"Adzuna::API::Response::JobSearchResults","results":[' +
            String.join(jobs, ',') +
            ']}';
    }

    private static String goodFeed() {
        return feed(
            new List<String>{
                job(
                    'Salesforce Developer',
                    'Infosys Limited',
                    'https://www.adzuna.in/details/1',
                    'Pune, Maharashtra',
                    new List<String>{ 'India', 'Maharashtra', 'Pune' },
                    'Build <b>Apex</b> and LWC.'
                ),
                job(
                    'Salesforce Administrator',
                    'Acme',
                    'https://www.adzuna.in/details/2',
                    'Chennai, Tamil Nadu',
                    new List<String>{ 'India', 'Tamil Nadu', 'Chennai' },
                    'Admin role.'
                ),
                job(
                    'Java Developer',
                    'Third Co',
                    'https://www.adzuna.in/details/3',
                    'Pune',
                    new List<String>{ 'India' },
                    'Pure Java.'
                ),
                job(
                    'Salesforce Tester',
                    'Bad Url Co',
                    'http://insecure.example.com/x',
                    'Pune',
                    new List<String>(),
                    'x'
                ),
                job('Salesforce Lead', '', 'https://www.adzuna.in/details/5', 'Pune', new List<String>(), 'x')
            }
        );
    }

    @IsTest
    static void parseKeepsOnlyValidSalesforceJobsAndMapsLocations() {
        AdzunaFeed.Summary s = new AdzunaFeed.Summary();
        List<AdzunaFeed.Candidate> found = AdzunaFeed.parse(goodFeed(), s);

        Assert.areEqual(2, found.size());
        Assert.areEqual(3, s.invalid);
        Assert.areEqual('Pune', found[0].location);
        Assert.areEqual('Other', found[1].location);
        Assert.isTrue(found[1].listedLocation.contains('Chennai'), found[1].listedLocation);
        Assert.areEqual('Build Apex and LWC.', found[0].snippet);
        Assert.areEqual('Remote', AdzunaFeed.mapLocation('Remote, India'));
        Assert.areEqual('Bengaluru', AdzunaFeed.mapLocation('India, Karnataka, Bangalore'));
        Assert.areEqual('Other', AdzunaFeed.mapLocation(null));
    }

    @IsTest
    static void aPassingMentionOfSalesforceInTheSnippetIsNotEnough() {
        String body = feed(
            new List<String>{
                job(
                    'B2B Sales Executive',
                    'Weekday',
                    'https://www.adzuna.in/d/1',
                    'Pune',
                    new List<String>(),
                    'You know Salesforce CRM.'
                ),
                job(
                    'Platform Developer',
                    'Acme',
                    'https://www.adzuna.in/d/2',
                    'Pune',
                    new List<String>(),
                    'Strong Apex skills.'
                )
            }
        );
        AdzunaFeed.Summary s = new AdzunaFeed.Summary();
        List<AdzunaFeed.Candidate> found = AdzunaFeed.parse(body, s);

        Assert.areEqual(1, found.size());
        Assert.areEqual('Platform Developer', found[0].title);
        Assert.areEqual(1, s.invalid);
    }

    @IsTest
    static void parseSurvivesBrokenJsonAndStopsAtTheCap() {
        AdzunaFeed.Summary s = new AdzunaFeed.Summary();
        Assert.isTrue(AdzunaFeed.parse('nope', s).isEmpty());
        Assert.isTrue(AdzunaFeed.parse('{"results":"x"}', s).isEmpty());
        Assert.isTrue(AdzunaFeed.parse('{"results":[1,"a"]}', s).isEmpty());
        List<String> many = new List<String>();
        for (Integer i = 0; i < AdzunaFeed.MAX_JOBS + 5; i++) {
            many.add(
                job(
                    'Salesforce Dev ' + i,
                    'Co ' + i,
                    'https://www.adzuna.in/d/' + i,
                    'Pune',
                    new List<String>(),
                    'x'
                )
            );
        }
        Assert.areEqual(AdzunaFeed.MAX_JOBS, AdzunaFeed.parse(feed(many), s).size());
    }

    @IsTest
    static void withoutKeysNothingIsFetchedOrLogged() {
        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('keys are not set'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void runSavesScoredCreditedOpeningsAndNeverLogsTheKeys() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();

        Assert.isTrue(s.fetched);
        Assert.areEqual(2, s.created, s.message);
        Assert.isTrue(
            lastUrl.startsWith(
                'https://api.adzuna.com/v1/api/jobs/in/search/1?app_id=test-id&app_key=test-key-9999'
            ),
            lastUrl
        );
        Job_Opening__c o = [
            SELECT Location__c, Source__c, Status__c, Job_URL__c, Job_Description__c, Match_Score__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Developer'
        ];
        Assert.areEqual('Pune', o.Location__c);
        Assert.areEqual('Adzuna', o.Source__c);
        Assert.areEqual('Verification Pending', o.Status__c);
        Assert.areEqual('https://www.adzuna.in/details/1', o.Job_URL__c);
        Assert.isTrue(o.Job_Description__c.startsWith('Source: Adzuna'));
        Assert.areEqual(85, o.Match_Score__c, 'Infosys 30 + skills 30 + Pune 15 + experience unknown 10');
        Job_Opening__c chennai = [
            SELECT Match_Score__c, Job_Description__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Administrator'
        ];
        Assert.isTrue(
            chennai.Job_Description__c.contains('Location (as listed): India, Tamil Nadu, Chennai'),
            chennai.Job_Description__c
        );
        Assert.areEqual(
            40,
            chennai.Match_Score__c,
            'skills 30 + experience unknown 10; an Indian city is not zeroed'
        );
        for (Integration_Log__c entry : [SELECT Message__c FROM Integration_Log__c]) {
            Assert.isFalse(entry.Message__c.contains('test-key'), 'The key must never reach a log.');
            Assert.isFalse(entry.Message__c.contains('test-id'));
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
        AdzunaFeed.Summary s = AdzunaFeed.run();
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
            Message__c = AdzunaFeed.LOG_PREFIX + 'earlier',
            Correlation_Id__c = AdzunaFeed.RUN_KEY
        );

        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('already fetched'), s.message);
    }

    @IsTest
    static void aRefusedKeyIsReportedWithoutEchoingIt() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(401, '', false));
        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.isTrue(s.message.contains('401') && s.message.contains('Check the App ID'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Warning', entry.Level__c);
        Assert.isFalse(entry.Message__c.contains('test-key'));
    }

    @IsTest
    static void aServerErrorAndANetworkErrorSaveNothing() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(500, '', false));
        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();
        Assert.isFalse(s.fetched);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
    }

    @IsTest
    static void aNetworkErrorLogsOnlyTheErrorType() {
        keys();
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, '', true));
        Test.startTest();
        AdzunaFeed.Summary s = AdzunaFeed.run();
        Test.stopTest();

        Assert.isTrue(s.message.contains('Could not reach'));
        Integration_Log__c entry = [SELECT Message__c FROM Integration_Log__c];
        Assert.isTrue(entry.Message__c.contains('CalloutException'));
        Assert.isFalse(entry.Message__c.contains('simulated'));
        Assert.isFalse(entry.Message__c.contains('test-key'));
    }
}
