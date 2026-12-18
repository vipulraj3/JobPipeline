@IsTest
private class FollowUpSchedulerTest {
    private static void setAutomation(Boolean enabled) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = enabled,
            Test_Mode__c = true
        );
    }

    private static Job_Application__c makeDueApplication() {
        Company__c company = new Company__c(Name = 'Acme');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(
            Name = 'Asha Rao',
            Company__c = company.Id,
            Email__c = 'asha@example.com',
            Email_Verified__c = true,
            Email_Source__c = 'Job post'
        );
        insert recruiter;
        Job_Opening__c opening = new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = 'Shortlisted'
        );
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = 'Applied',
            Channel__c = 'Email',
            Applied_Date__c = Date.today().addDays(-10),
            Follow_Up_Count__c = 0,
            Next_Follow_Up_Date__c = Date.today().addDays(-1),
            Automated_Follow_Up_Enabled__c = true
        );
        insert app;
        insert new Email_Template__c(
            Name = 'F1',
            Template_Type__c = 'Follow-up 1',
            Active__c = true,
            Subject__c = 'Following up: {{Job_Title}}',
            Body__c = 'Hi {{Recruiter_First_Name}}.'
        );
        return app;
    }

    @IsTest
    static void doesNothingWhileAutomationIsOff() {
        setAutomation(false);
        Job_Application__c app = makeDueApplication();

        Test.startTest();
        new FollowUpScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        Assert.isNull(FollowUpScheduler.lastSummary, 'The planner must not run while automation is off.');
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c WHERE Job_Application__c = :app.Id]);
    }

    @IsTest
    static void runsThePlannerAndWritesOneInfoLineWhenAutomationIsOn() {
        setAutomation(true);
        Job_Application__c app = makeDueApplication();

        Test.startTest();
        new FollowUpScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        Assert.areEqual(1, FollowUpScheduler.lastSummary.draftsCreated);
        Assert.areEqual(
            1,
            [
                SELECT COUNT()
                FROM Communication_Log__c
                WHERE Job_Application__c = :app.Id AND Status__c = 'Draft'
            ]
        );
        List<Integration_Log__c> logs = [
            SELECT Level__c, Message__c
            FROM Integration_Log__c
            WHERE Source__c = 'Follow-up Job'
        ];
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Info', logs[0].Level__c);
        Assert.isTrue(logs[0].Message__c.contains('1 draft(s) created'), logs[0].Message__c);
    }

    @IsTest
    static void aQuietRunWritesNoLogLine() {
        setAutomation(true);

        Test.startTest();
        new FollowUpScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        Assert.areEqual(0, FollowUpScheduler.lastSummary.due);
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c WHERE Source__c = 'Follow-up Job']);
    }

    @IsTest
    static void aFailureIsRecordedAndNotThrown() {
        setAutomation(true);
        FollowUpScheduler.forceFailure = true;

        Test.startTest();
        new FollowUpScheduler().execute((SchedulableContext) null);
        Test.stopTest();

        List<Integration_Log__c> logs = [
            SELECT Level__c, Message__c
            FROM Integration_Log__c
            WHERE Source__c = 'Follow-up Job'
        ];
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Error', logs[0].Level__c);
        Assert.isFalse(
            logs[0].Message__c.contains('simulated failure'),
            'Only the error type is written, never its text.'
        );
    }

    @IsTest
    static void schedulingTwiceKeepsOneScheduleAndUnscheduleRemovesIt() {
        FollowUpScheduler.unschedule(); // start clean even when the real job is scheduled
        Test.startTest();
        String first = FollowUpScheduler.scheduleDaily();
        String second = FollowUpScheduler.scheduleDaily();
        Integer whileScheduled = [
            SELECT COUNT()
            FROM CronTrigger
            WHERE CronJobDetail.Name = :FollowUpScheduler.JOB_NAME
        ];
        String removed = FollowUpScheduler.unschedule();
        Integer afterRemoval = [
            SELECT COUNT()
            FROM CronTrigger
            WHERE CronJobDetail.Name = :FollowUpScheduler.JOB_NAME
        ];
        Test.stopTest();

        Assert.isTrue(first.startsWith('Scheduled'), first);
        Assert.areEqual('Already scheduled.', second);
        Assert.areEqual(1, whileScheduled);
        Assert.areEqual('1 schedule(s) removed.', removed);
        Assert.areEqual(0, afterRemoval);
    }
}
