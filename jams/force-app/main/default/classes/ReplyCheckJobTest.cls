@IsTest
private class ReplyCheckJobTest {
    private static void setAutomation(Boolean enabled) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = enabled,
            Test_Mode__c = true
        );
    }

    private static Integer queuedJobs() {
        return [
            SELECT COUNT()
            FROM AsyncApexJob
            WHERE JobType = 'Queueable' AND ApexClass.Name = 'ReplyCheckJob'
        ];
    }

    @IsTest
    static void scheduleDoesNothingWhileAutomationIsOff() {
        setAutomation(false);
        Test.startTest();
        new ReplyCheckScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        Assert.areEqual(0, queuedJobs());
    }

    @IsTest
    static void scheduleQueuesTheJobWhenAutomationIsOn() {
        setAutomation(true);
        Test.startTest();
        new ReplyCheckScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        Assert.areEqual(1, queuedJobs());
    }

    @IsTest
    static void queuedJobDoesNothingWhileAutomationIsOff() {
        setAutomation(false);
        Test.startTest();
        new ReplyCheckJob().execute((QueueableContext) null);
        Test.stopTest();

        Assert.isNull(ReplyCheckJob.lastSummary, 'The detector must not run while automation is off.');
    }

    @IsTest
    static void queuedJobRunsTheDetectorWhenAutomationIsOn() {
        setAutomation(true);
        Test.startTest();
        new ReplyCheckJob().execute((QueueableContext) null);
        Test.stopTest();

        Assert.isNotNull(ReplyCheckJob.lastSummary);
        Assert.areEqual(0, ReplyCheckJob.lastSummary.threadsChecked);
    }

    @IsTest
    static void aFailureIsRecordedAndNotThrown() {
        setAutomation(true);
        ReplyCheckJob.forceFailure = true;
        Test.startTest();
        new ReplyCheckJob().execute((QueueableContext) null);
        Test.stopTest();

        List<Integration_Log__c> logs = [
            SELECT Level__c, Message__c
            FROM Integration_Log__c
            WHERE Source__c = 'Gmail Sync'
        ];
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Error', logs[0].Level__c);
        Assert.isFalse(
            logs[0].Message__c.contains('simulated failure'),
            'Only the error type is written, never its text.'
        );
    }

    @IsTest
    static void schedulingTwiceKeepsOneSchedule() {
        ReplyCheckScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        String first = ReplyCheckScheduler.scheduleEveryFourHours();
        String second = ReplyCheckScheduler.scheduleEveryFourHours();
        Test.stopTest();

        Assert.isTrue(first.startsWith('Scheduled'), first);
        Assert.areEqual('Already scheduled.', second);
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :ReplyCheckScheduler.JOB_NAME]
        );
    }

    @IsTest
    static void unscheduleRemovesTheSchedule() {
        ReplyCheckScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        ReplyCheckScheduler.scheduleEveryFourHours();
        String result = ReplyCheckScheduler.unschedule();
        Test.stopTest();

        Assert.areEqual('1 schedule(s) removed.', result);
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :ReplyCheckScheduler.JOB_NAME]
        );
    }
}
