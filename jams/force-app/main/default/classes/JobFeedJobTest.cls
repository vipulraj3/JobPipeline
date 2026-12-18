@IsTest
private class JobFeedJobTest {

    private static void automation(Boolean enabled) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = enabled);
    }

    @IsTest
    static void stepsRunInOrderAndTheChainEnds() {
        Assert.areEqual('adzuna', JobFeedJob.nextStep('remotive'));
        Assert.areEqual('jooble', JobFeedJob.nextStep('adzuna'));
        Assert.areEqual('jsearch', JobFeedJob.nextStep('jooble'));
        Assert.areEqual('digest', JobFeedJob.nextStep('jsearch'));
        Assert.isNull(JobFeedJob.nextStep('digest'));
        Assert.isNull(JobFeedJob.nextStep('unknown'));
    }

    @IsTest
    static void nothingRunsWhileAutomationIsOff() {
        automation(false);
        Test.startTest();
        new JobFeedJob('adzuna').execute(null);
        Test.stopTest();

        Assert.isNull(JobFeedJob.lastMessage, 'No step may run.');
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'JobFeedJob']);
    }

    @IsTest
    static void theAdzunaStepStopsPoliteWhenNoKeysAreSet() {
        automation(true);
        Test.startTest();
        new JobFeedJob('adzuna').execute(null);
        Test.stopTest();

        Assert.isTrue(JobFeedJob.lastMessage.contains('keys are not set'), JobFeedJob.lastMessage);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void theDigestStepSendsNothingWhenNothingQualifies() {
        automation(true);
        Test.startTest();
        new JobFeedJob('digest').execute(null);
        Test.stopTest();

        Assert.isTrue(JobFeedJob.lastMessage.contains('No new important jobs'), JobFeedJob.lastMessage);
    }

    @IsTest
    static void aFailedStepIsLoggedWithDetailButNeverWithSecrets() {
        automation(true);
        JobFeedJob.forceFailure = true;
        Test.startTest();
        new JobFeedJob('remotive').execute(null);
        Test.stopTest();

        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Error', entry.Level__c);
        // Enough to debug an unattended failure: step, type, message and line.
        Assert.isTrue(entry.Message__c.startsWith('Daily job search failed at remotive: '), entry.Message__c);
        Assert.isTrue(entry.Message__c.contains('System.IllegalArgumentException'), entry.Message__c);
        Assert.isTrue(entry.Message__c.contains('simulated failure'), entry.Message__c);
        Assert.isTrue(entry.Message__c.contains('line '), entry.Message__c);
        Assert.isNull(JobFeedJob.lastMessage);
    }

    @IsTest
    static void loggedMessagesNeverCarryCredentials() {
        String leak = 'GET https://api.adzuna.com/v1/api/jobs?app_id=abc123&app_key=s3cr3t&what=x failed';
        String safe = FeedOpeningSaver.redact(leak);
        Assert.isFalse(safe.contains('s3cr3t'), safe);
        Assert.isFalse(safe.contains('abc123'), safe);
        Assert.isTrue(safe.contains('app_key=REDACTED'), safe);
        Assert.isTrue(safe.contains('app_id=REDACTED'), safe);
        Assert.isTrue(safe.contains('what=x'), 'Non-secret parameters survive.');
        Assert.isNull(FeedOpeningSaver.redact(null));
    }

    @IsTest
    static void theJoobleAndJSearchStepsStopPoliteWhenNoKeysAreSet() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true);
        Test.startTest();
        new JobFeedJob('jooble').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('Jooble key is not set'), JobFeedJob.lastMessage);
        JSearchFeed.credentialMissingOverride = true;
        new JobFeedJob('jsearch').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('JSearch key is not set'), JobFeedJob.lastMessage);
        JSearchFeed.credentialMissingOverride = false;
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }
}
