@IsTest
private class OutreachSchedulerTest {
    @IsTest
    static void schedulingTwiceKeepsOneScheduleAndUnscheduleRemovesIt() {
        OutreachScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        String first = OutreachScheduler.scheduleWeekdays();
        String second = OutreachScheduler.scheduleWeekdays();
        Boolean scheduled = OutreachScheduler.isScheduled();
        String removed = OutreachScheduler.unschedule();
        Test.stopTest();

        Assert.isTrue(first.startsWith('Scheduled'), first);
        Assert.areEqual('Already scheduled.', second);
        Assert.isTrue(scheduled);
        Assert.areEqual('1 schedule(s) removed.', removed);
        Assert.isFalse(OutreachScheduler.isScheduled());
    }

    @IsTest
    static void firingDoesNothingUnlessBothSwitchesAreOn() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true, Test_Mode__c = true);
        OutreachConfig.testOverride = new Outreach_Setting__c(Enabled__c = false);
        new OutreachScheduler().execute(null);
        Assert.isNull(OutreachScheduler.lastMessage);

        OutreachConfig.testOverride = new Outreach_Setting__c(
            Enabled__c = true,
            Send_To_Real_Recipients__c = true
        );
        new OutreachScheduler().execute(null);
        Assert.isTrue(
            OutreachScheduler.lastMessage.contains('0 new email(s)'),
            OutreachScheduler.lastMessage
        );
    }
}
