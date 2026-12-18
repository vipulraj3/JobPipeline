@IsTest
private class RetryServiceTest {
    private static void automation(Boolean enabled) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = enabled,
            Test_Mode__c = true
        );
    }

    private static Integration_Log__c dueLog(String key, Integer retries) {
        return new Integration_Log__c(
            Source__c = 'Other',
            Level__c = 'Error',
            Message__c = 'failed',
            Correlation_Id__c = key,
            Retry_Count__c = retries,
            Next_Retry_At__c = Datetime.now().addMinutes(-1)
        );
    }

    @IsTest
    static void delaysGrowAndStopAfterThreeRetries() {
        Assert.areEqual(15, RetryService.delayAfter(0));
        Assert.areEqual(60, RetryService.delayAfter(1));
        Assert.areEqual(240, RetryService.delayAfter(2));
        Assert.isNull(RetryService.delayAfter(3));
        Assert.areEqual(15, RetryService.delayAfter(null));
    }

    @IsTest
    static void failureLogCarriesTheRetryOnlyWhileOneIsLeft() {
        Integration_Log__c first = RetryService.failureLog(
            'Other',
            'boom',
            RetryService.feedKey('remotive'),
            0
        );
        Assert.areEqual('Error', first.Level__c);
        Assert.areEqual('retry:feed:remotive', first.Correlation_Id__c);
        Assert.areEqual(0, first.Retry_Count__c);
        Assert.isNotNull(first.Next_Retry_At__c);

        Integration_Log__c last = RetryService.failureLog('Other', 'boom', RetryService.REPLY_CHECK_KEY, 3);
        Assert.isNull(last.Next_Retry_At__c);
    }

    @IsTest
    static void onlyReadOnlyJobsAreRetried() {
        Assert.isTrue(RetryService.isRetryableFeedStep('remotive'));
        Assert.isTrue(RetryService.isRetryableFeedStep('adzuna'));
        Assert.isFalse(
            RetryService.isRetryableFeedStep('digest'),
            'The digest sends email, so it is never retried.'
        );
        Assert.isNull(RetryService.jobFor(RetryService.feedKey('digest'), 1));
        Assert.isNull(RetryService.jobFor('retry:unknown', 1));
        Assert.isNotNull(RetryService.jobFor(RetryService.REPLY_CHECK_KEY, 1));
        Assert.isNotNull(RetryService.jobFor(RetryService.feedKey('adzuna'), 1));
    }

    @IsTest
    static void nothingRunsWhileAutomationIsOff() {
        automation(false);
        insert dueLog(RetryService.REPLY_CHECK_KEY, 0);

        RetryService.RunResult result = RetryService.runDue();

        Assert.areEqual(0, result.queued);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Next_Retry_At__c != NULL]);
    }

    @IsTest
    static void dueRetriesAreQueuedOnceAndRescheduledOnFailure() {
        automation(true);
        JobFeedJob.forceFailure = true;
        ReplyCheckJob.forceFailure = true;
        Integration_Log__c feed = dueLog(RetryService.feedKey('remotive'), 0);
        Integration_Log__c reply = dueLog(RetryService.REPLY_CHECK_KEY, 0);
        Integration_Log__c sameKey = dueLog(RetryService.REPLY_CHECK_KEY, 0);
        Integration_Log__c notDue = dueLog(RetryService.feedKey('adzuna'), 0);
        notDue.Next_Retry_At__c = Datetime.now().addHours(2);
        insert new List<Integration_Log__c>{ feed, reply, sameKey, notDue };

        Test.startTest();
        RetryService.RunResult result = RetryService.runDue();
        Test.stopTest();

        Assert.areEqual(2, result.queued);
        Assert.areEqual(1, result.skipped);
        Assert.isNull([SELECT Next_Retry_At__c FROM Integration_Log__c WHERE Id = :feed.Id].Next_Retry_At__c);
        Assert.isNull(
            [SELECT Next_Retry_At__c FROM Integration_Log__c WHERE Id = :reply.Id].Next_Retry_At__c
        );
        Assert.isNotNull(
            [SELECT Next_Retry_At__c FROM Integration_Log__c WHERE Id = :notDue.Id].Next_Retry_At__c
        );

        // Both retries failed again (forced), so each wrote a new log for retry number 2.
        List<Integration_Log__c> again = [
            SELECT Correlation_Id__c, Retry_Count__c, Next_Retry_At__c
            FROM Integration_Log__c
            WHERE Retry_Count__c = 1
        ];
        Assert.areEqual(2, again.size());
        for (Integration_Log__c log : again) {
            Assert.isNotNull(log.Next_Retry_At__c);
        }
    }

    @IsTest
    static void aLogThatUsedEveryRetryIsSkipped() {
        automation(true);
        insert dueLog(RetryService.REPLY_CHECK_KEY, 3);

        RetryService.RunResult result = RetryService.runDue();

        Assert.areEqual(0, result.queued);
        Assert.areEqual(1, result.skipped);
    }

    @IsTest
    static void aRetriedFeedStepDoesNotStartTheRestOfTheChain() {
        automation(true);
        JobFeedJob.forceFailure = true;
        Test.startTest();
        new JobFeedJob('remotive', 1).execute(null);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'JobFeedJob']);
        Integration_Log__c log = [
            SELECT Retry_Count__c, Next_Retry_At__c, Correlation_Id__c
            FROM Integration_Log__c
        ];
        Assert.areEqual(1, log.Retry_Count__c);
        Assert.areEqual('retry:feed:remotive', log.Correlation_Id__c);
        Assert.isNotNull(log.Next_Retry_At__c);
    }
}
