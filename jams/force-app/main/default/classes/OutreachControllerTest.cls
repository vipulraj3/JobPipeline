@IsTest
private class OutreachControllerTest {
    @IsTest
    static void overviewShowsSwitchesCountsAndRecentEmails() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true, Test_Mode__c = true);
        OutreachConfig.testOverride = new Outreach_Setting__c(Enabled__c = true, Daily_Limit__c = 5);
        RecruiterCsvImporter.Result imported = OutreachController.importManagers(
            'name,email,company\nNeha,neha@infosys.example.com,Infosys'
        );
        Assert.areEqual(1, imported.created);

        Recruiter__c r = [SELECT Id, Company__c FROM Recruiter__c];
        // Import leaves managers unverified, so do the step a person would do before outreach
        // can email anyone. ov.managers counts verified managers only.
        update new Recruiter__c(Id = r.Id, Email_Verified__c = true);
        Job_Opening__c o = new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = r.Company__c,
            Location__c = 'Pune'
        );
        insert o;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = o.Id,
            Recruiter__c = r.Id,
            Channel__c = 'Email',
            Status__c = 'Applied',
            Applied_Date__c = Date.today(),
            Outreach__c = true
        );
        insert app;
        insert new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Sent',
            Subject__c = 's',
            Body__c = 'b',
            To_Email__c = 'neha@infosys.example.com',
            Sent_At__c = Datetime.now(),
            Idempotency_Key__c = 'ctl:' + app.Id
        );

        OutreachController.Overview ov = OutreachController.getOverview();
        Assert.isTrue(ov.enabled);
        Assert.isFalse(ov.realRecipients);
        Assert.areEqual(5, ov.dailyLimit);
        Assert.areEqual(1, ov.managers);
        Assert.areEqual(1, ov.sentToday);
        Assert.areEqual(1, ov.awaitingReply);
        Assert.areEqual(1, ov.recent.size());
        Assert.areEqual('First email', ov.recent[0].type);
        Assert.areEqual('Infosys', ov.recent[0].company);
    }

    @IsTest
    static void runNowAndSchedulingAreExposed() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = false);
        Assert.isTrue(OutreachController.runNow().contains('Automation is off'));
        OutreachController.unscheduleNow();
        Test.startTest();
        Assert.isTrue(OutreachController.scheduleNow().startsWith('Scheduled'));
        Assert.areEqual('1 schedule(s) removed.', OutreachController.unscheduleNow());
        Test.stopTest();
    }
}
