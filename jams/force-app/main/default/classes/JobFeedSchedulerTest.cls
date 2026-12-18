@IsTest
private class JobFeedSchedulerTest {
    private class EmptyFeedMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"jobs":[]}');
            return res;
        }
    }

    @IsTest
    static void schedulingIsOptInAndCanBeRemoved() {
        JobFeedScheduler.unschedule(); // start clean even when the real job is scheduled
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JobFeedScheduler.JOB_NAME]
        );

        Test.startTest();
        String first = JobFeedScheduler.scheduleDaily();
        String second = JobFeedScheduler.scheduleDaily();
        Test.stopTest();

        Assert.isTrue(first.startsWith('Scheduled'), first);
        Assert.areEqual('Already scheduled.', second);
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JobFeedScheduler.JOB_NAME]
        );

        Assert.areEqual('1 schedule(s) removed.', JobFeedScheduler.unschedule());
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :JobFeedScheduler.JOB_NAME]
        );
        Assert.areEqual('0 schedule(s) removed.', JobFeedScheduler.unschedule());
    }

    @IsTest
    static void firingDoesNothingWhileAutomationIsOff() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = false);
        Test.startTest();
        new JobFeedScheduler().execute(null);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'JobFeedJob']);
    }

    @IsTest
    static void firingStartsTheChainWhenAutomationIsOn() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true);
        Test.setMock(HttpCalloutMock.class, new EmptyFeedMock());
        Test.startTest();
        new JobFeedScheduler().execute(null);
        Test.stopTest();

        Assert.isTrue([SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'JobFeedJob'] >= 1);
    }
}
