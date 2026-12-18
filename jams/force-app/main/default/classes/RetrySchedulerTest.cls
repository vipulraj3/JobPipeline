@IsTest
private class RetrySchedulerTest {
    @IsTest
    static void schedulingTwiceKeepsOneSchedule() {
        RetryScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        String first = RetryScheduler.scheduleHourly();
        String second = RetryScheduler.scheduleHourly();
        Test.stopTest();

        Assert.isTrue(first.startsWith('Scheduled'), first);
        Assert.areEqual('Already scheduled.', second);
        Assert.areEqual(
            1,
            [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :RetryScheduler.JOB_NAME]
        );
    }

    @IsTest
    static void unscheduleRemovesIt() {
        RetryScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        RetryScheduler.scheduleHourly();
        String result = RetryScheduler.unschedule();
        Test.stopTest();

        Assert.areEqual('Unscheduled.', result);
        Assert.areEqual('Not scheduled.', RetryScheduler.unschedule());
    }

    @IsTest
    static void runningWithAutomationOffDoesNothing() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = false, Test_Mode__c = true);
        Test.startTest();
        new RetryScheduler().execute(null);
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name IN ('JobFeedJob', 'ReplyCheckJob')]
        );
    }
}
