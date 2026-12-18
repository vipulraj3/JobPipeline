@IsTest
private class ApplicationLifecycleTest {
    private static List<Job_Application__c> createApplications(Integer count, Boolean automated) {
        Recruiter__c recruiter = new Recruiter__c(
            Name = 'Test Recruiter',
            Email__c = 'recruiter@example.com',
            Email_Source__c = 'Other',
            Email_Verified__c = true
        );
        insert recruiter;

        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Integer i = 0; i < count; i++) {
            openings.add(new Job_Opening__c(Name = 'Role ' + i));
        }
        insert openings;

        List<Job_Application__c> applications = new List<Job_Application__c>();
        for (Job_Opening__c opening : openings) {
            applications.add(
                new Job_Application__c(
                    Job_Opening__c = opening.Id,
                    Recruiter__c = recruiter.Id,
                    Channel__c = 'Email',
                    Automated_Follow_Up_Enabled__c = automated
                )
            );
        }
        insert applications;
        return applications;
    }

    private static Job_Application__c reload(Id applicationId) {
        return [
            SELECT
                Status__c,
                Applied_Date__c,
                Follow_Up_Count__c,
                Next_Follow_Up_Date__c,
                Last_Reply_Date__c,
                Automated_Follow_Up_Enabled__c
            FROM Job_Application__c
            WHERE Id = :applicationId
        ];
    }

    @IsTest
    static void applyingSetsDateCountAndFirstFollowUp() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(First_Follow_Up_Business_Days__c = 3);
        Job_Application__c application = createApplications(1, true)[0];

        application.Status__c = 'Applied';
        update application;

        Job_Application__c saved = reload(application.Id);
        Assert.areEqual(Date.today(), saved.Applied_Date__c);
        Assert.areEqual(0, saved.Follow_Up_Count__c);
        Assert.areEqual(BusinessDayCalculator.addBusinessDays(Date.today(), 3), saved.Next_Follow_Up_Date__c);
        Assert.isTrue(saved.Automated_Follow_Up_Enabled__c, 'Applying must not switch automation off');
    }

    @IsTest
    static void explicitDatesAreNotOverwritten() {
        Job_Application__c application = createApplications(1, false)[0];
        Date appliedOn = Date.today().addDays(-10);
        Date followUpOn = Date.today().addDays(2);

        application.Status__c = 'Applied';
        application.Applied_Date__c = appliedOn;
        application.Next_Follow_Up_Date__c = followUpOn;
        update application;

        Job_Application__c saved = reload(application.Id);
        Assert.areEqual(appliedOn, saved.Applied_Date__c);
        Assert.areEqual(followUpOn, saved.Next_Follow_Up_Date__c);
    }

    @IsTest
    static void replyStopsFollowUpsAndRecordsTheDate() {
        Job_Application__c application = createApplications(1, true)[0];
        application.Status__c = 'Applied';
        update application;

        application.Status__c = 'Replied';
        update application;

        Job_Application__c saved = reload(application.Id);
        Assert.isNull(saved.Next_Follow_Up_Date__c);
        Assert.isFalse(saved.Automated_Follow_Up_Enabled__c);
        Assert.areEqual(Date.today(), saved.Last_Reply_Date__c);
    }

    @IsTest
    static void everyStoppingStatusClearsFollowUps() {
        List<String> stopping = new List<String>{
            'Replied',
            'Interview',
            'Offer',
            'Rejected',
            'Withdrawn',
            'Closed'
        };
        List<Job_Application__c> applications = createApplications(stopping.size(), true);
        for (Integer i = 0; i < applications.size(); i++) {
            applications[i].Status__c = 'Applied';
        }
        update applications;

        for (Integer i = 0; i < applications.size(); i++) {
            applications[i].Status__c = stopping[i];
        }
        update applications;

        for (Job_Application__c application : applications) {
            Job_Application__c saved = reload(application.Id);
            Assert.isNull(saved.Next_Follow_Up_Date__c, saved.Status__c + ' must clear the follow-up date');
            Assert.isFalse(
                saved.Automated_Follow_Up_Enabled__c,
                saved.Status__c + ' must switch automation off'
            );
        }
    }

    @IsTest
    static void unrelatedStatusLeavesDatesAlone() {
        Job_Application__c application = createApplications(1, false)[0];
        application.Status__c = 'Applied';
        update application;
        Date before = reload(application.Id).Next_Follow_Up_Date__c;

        application.Status__c = 'Follow-up Due';
        update application;

        Assert.areEqual(before, reload(application.Id).Next_Follow_Up_Date__c);
    }

    @IsTest
    static void bulkStatusChangeOf200() {
        List<Job_Application__c> applications = createApplications(200, false);
        for (Job_Application__c application : applications) {
            application.Status__c = 'Applied';
        }

        Test.startTest();
        update applications;
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Job_Application__c WHERE Next_Follow_Up_Date__c != NULL]);
    }
}
