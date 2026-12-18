@IsTest
private class RemotiveFeedTest {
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
            System.assertEquals('GET', req.getMethod());
            System.assert(req.getEndpoint().startsWith('https://remotive.com/api/remote-jobs'));
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(body);
            return res;
        }
    }

    private static String job(String title, String company, String url, String tags, String description) {
        return JSON.serialize(
            new Map<String, Object>{
                'title' => title,
                'company_name' => company,
                'url' => url,
                'job_type' => 'full_time',
                'candidate_required_location' => 'Worldwide',
                'tags' => tags == null ? new List<String>() : tags.split(','),
                'description' => description
            }
        );
    }

    private static String feed(List<String> jobs) {
        return '{"job-count":' + jobs.size() + ',"jobs":[' + String.join(jobs, ',') + ']}';
    }

    private static String goodFeed() {
        return feed(
            new List<String>{
                job(
                    'Salesforce Developer',
                    'Remote Co',
                    'https://remotive.com/remote-jobs/software-dev/1',
                    'salesforce,apex',
                    '<p>Build <b>Apex</b> &amp; LWC.</p><ul><li>Remote</li></ul>'
                ),
                job(
                    'Senior Engineer',
                    'Other Co',
                    'https://remotive.com/remote-jobs/software-dev/2',
                    'java',
                    'We use Salesforce heavily.'
                ),
                job(
                    'Java Engineer',
                    'Third Co',
                    'https://remotive.com/remote-jobs/software-dev/3',
                    'java',
                    'Pure Java role.'
                ),
                job('Salesforce Admin', 'Bad Url Co', 'http://insecure.example.com/x', 'salesforce', 'x'),
                job(
                    'Salesforce Tester',
                    '',
                    'https://remotive.com/remote-jobs/software-dev/5',
                    'salesforce',
                    'x'
                )
            }
        );
    }

    @IsTest
    static void parseKeepsOnlyValidSalesforceJobs() {
        RemotiveFeed.Summary s = new RemotiveFeed.Summary();
        List<RemotiveFeed.Candidate> found = RemotiveFeed.parse(goodFeed(), s);

        Assert.areEqual(2, found.size());
        Assert.areEqual(3, s.invalid, 'Java-only, insecure URL and missing company are skipped.');
        Assert.areEqual('Salesforce Developer', found[0].title);
        Assert.areEqual('salesforce, apex', found[0].skills);
        Assert.isTrue(found[0].description.contains('Source: Remotive'));
        Assert.isTrue(found[0].description.contains('Who can apply: Worldwide'));
        Assert.isTrue(found[0].description.contains('Build Apex & LWC.'), found[0].description);
        Assert.isFalse(found[0].description.contains('<b>'));
    }

    @IsTest
    static void parseSurvivesBrokenOrUnexpectedJson() {
        RemotiveFeed.Summary s = new RemotiveFeed.Summary();
        Assert.isTrue(RemotiveFeed.parse('not json', s).isEmpty());
        Assert.isTrue(RemotiveFeed.parse('[1,2]', s).isEmpty());
        Assert.isTrue(RemotiveFeed.parse('{"jobs":"x"}', s).isEmpty());
        Assert.isTrue(RemotiveFeed.parse('{"jobs":[1,"a"]}', s).isEmpty());
    }

    @IsTest
    static void parseStopsAtTheCap() {
        List<String> many = new List<String>();
        for (Integer i = 0; i < RemotiveFeed.MAX_JOBS + 10; i++) {
            many.add(job('Salesforce Dev ' + i, 'Co ' + i, 'https://remotive.com/j/' + i, 'salesforce', 'x'));
        }
        Assert.areEqual(
            RemotiveFeed.MAX_JOBS,
            RemotiveFeed.parse(feed(many), new RemotiveFeed.Summary()).size()
        );
    }

    @IsTest
    static void plainTextStripsTagsAndDecodesEntities() {
        Assert.areEqual('', RemotiveFeed.plainText(null));
        Assert.areEqual('A & B\nline two', RemotiveFeed.plainText('<p>A &amp; B</p><p>line two</p>'));
    }

    @IsTest
    static void runSavesNewOpeningsCreditedAndUnreviewed() {
        Company__c known = new Company__c(Name = 'REMOTE CO');
        insert known;

        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        RemotiveFeed.Summary s = RemotiveFeed.run();
        Test.stopTest();

        Assert.isTrue(s.fetched);
        Assert.areEqual(2, s.created, s.message);
        Assert.areEqual(1, s.companiesCreated, 'Only Other Co is new.');
        Job_Opening__c o = [
            SELECT
                Company__c,
                Location__c,
                Source__c,
                Status__c,
                Job_URL__c,
                Skills_Required__c,
                Job_Description__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Developer'
        ];
        Assert.areEqual(known.Id, o.Company__c);
        Assert.areEqual('Remote', o.Location__c);
        Assert.areEqual('Remotive', o.Source__c);
        Assert.areEqual('Verification Pending', o.Status__c);
        Assert.areEqual('https://remotive.com/remote-jobs/software-dev/1', o.Job_URL__c);
        Assert.isTrue(o.Job_Description__c.startsWith('Source: Remotive'));
        Integration_Log__c entry = [
            SELECT Level__c, Message__c
            FROM Integration_Log__c
            WHERE Source__c = 'Other'
        ];
        Assert.areEqual('Info', entry.Level__c);
        Assert.isTrue(entry.Message__c.startsWith(RemotiveFeed.LOG_PREFIX));
    }

    @IsTest
    static void alreadyKnownOpeningsAreNotSavedAgain() {
        Company__c company = new Company__c(Name = 'Remote Co');
        insert company;
        insert new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = company.Id,
            Location__c = 'Remote'
        );

        Test.setMock(HttpCalloutMock.class, new FeedMock(200, goodFeed(), false));
        Test.startTest();
        RemotiveFeed.Summary s = RemotiveFeed.run();
        Test.stopTest();

        Assert.areEqual(1, s.duplicates);
        Assert.areEqual(1, s.created);
        Assert.areEqual(2, [SELECT COUNT() FROM Job_Opening__c]);
    }

    @IsTest
    static void aSecondFetchWithinSixHoursIsRefusedWithoutCallingRemotive() {
        insert new Integration_Log__c(
            Source__c = 'Other',
            Level__c = 'Info',
            Message__c = RemotiveFeed.LOG_PREFIX + 'earlier',
            Correlation_Id__c = RemotiveFeed.RUN_KEY
        );

        Test.startTest();
        RemotiveFeed.Summary s = RemotiveFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.areEqual(0, s.created);
        Assert.isTrue(s.message.contains('already fetched'), s.message);
    }

    @IsTest
    static void aFailedFetchSavesNothingAndIsLogged() {
        Test.setMock(HttpCalloutMock.class, new FeedMock(500, '', false));
        Test.startTest();
        RemotiveFeed.Summary s = RemotiveFeed.run();
        Test.stopTest();

        Assert.isFalse(s.fetched);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Warning', entry.Level__c);
        Assert.isTrue(entry.Message__c.contains('500'));
    }

    @IsTest
    static void aNetworkErrorSavesNothingAndLogsOnlyTheErrorType() {
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, '', true));
        Test.startTest();
        RemotiveFeed.Summary s = RemotiveFeed.run();
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Job_Opening__c]);
        Assert.isTrue(s.message.contains('Could not reach'));
        Integration_Log__c entry = [SELECT Message__c FROM Integration_Log__c];
        Assert.isTrue(entry.Message__c.contains('CalloutException'));
        Assert.isFalse(entry.Message__c.contains('simulated'));
    }
}
