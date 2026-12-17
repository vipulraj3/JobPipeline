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
    static void aFailedStepIsLoggedByTypeOnlyAndTheChainContinues() {
        automation(true);
        JobFeedJob.forceFailure = true;
        Test.startTest();
        new JobFeedJob('remotive').execute(null);
        Test.stopTest();

        Integration_Log__c entry = [SELECT Level__c, Message__c FROM Integration_Log__c];
        Assert.areEqual('Error', entry.Level__c);
        Assert.areEqual('Daily job search failed at remotive: System.IllegalArgumentException', entry.Message__c);
        Assert.isFalse(entry.Message__c.contains('simulated'));
        Assert.isNull(JobFeedJob.lastMessage);
    }

    @IsTest
    static void theJoobleAndJSearchStepsStopPoliteWhenNoKeysAreSet() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true);
        Test.startTest();
        new JobFeedJob('jooble').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('Jooble key is not set'), JobFeedJob.lastMessage);
        new JobFeedJob('jsearch').execute(null);
        Assert.isTrue(JobFeedJob.lastMessage.contains('JSearch key is not set'), JobFeedJob.lastMessage);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }
}
