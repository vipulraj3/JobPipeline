@IsTest
private class FollowUpPlannerTest {
    private static Integer counter = 0;

    private static Recruiter__c makeRecruiter(Company__c company, Boolean verified, Boolean optOut) {
        Recruiter__c recruiter = new Recruiter__c(
            Name = 'Asha Rao',
            Company__c = company.Id,
            Email__c = 'asha' + counter + '@example.com',
            Email_Verified__c = verified,
            Opt_Out__c = optOut,
            Email_Source__c = verified ? 'Job post' : null
        );
        insert recruiter;
        return recruiter;
    }

    private static Job_Application__c makeApp(
        String status,
        Integer followUpCount,
        Date nextDate,
        Boolean automated,
        Boolean recruiterOptOut
    ) {
        counter++;
        Company__c company = new Company__c(Name = 'Acme ' + counter);
        insert company;
        Recruiter__c recruiter = makeRecruiter(company, true, recruiterOptOut);
        Job_Opening__c opening = new Job_Opening__c(
            Name = 'Salesforce Developer ' + counter,
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = 'Shortlisted'
        );
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = status,
            Channel__c = 'Email',
            Applied_Date__c = Date.today().addDays(-10),
            Follow_Up_Count__c = followUpCount,
            Next_Follow_Up_Date__c = nextDate,
            Automated_Follow_Up_Enabled__c = automated
        );
        insert app;
        return app;
    }

    private static Job_Application__c makeDueApp() {
        return makeApp('Applied', 0, Date.today().addDays(-1), true, false);
    }

    private static void makeTemplates() {
        insert new List<Email_Template__c>{
            new Email_Template__c(
                Name = 'F1',
                Template_Type__c = 'Follow-up 1',
                Active__c = true,
                Subject__c = 'Following up: {{Job_Title}}',
                Body__c = 'Hi {{Recruiter_First_Name}}, first nudge about {{Company}}.'
            ),
            new Email_Template__c(
                Name = 'F2',
                Template_Type__c = 'Follow-up 2',
                Active__c = true,
                Subject__c = 'Last follow-up: {{Job_Title}}',
                Body__c = 'Hi {{Recruiter_First_Name}}, final note about {{Company}}.'
            )
        };
    }

    private static List<Communication_Log__c> logsFor(Id appId) {
        return [
            SELECT Id, Type__c, Status__c, Subject__c, Body__c, To_Email__c, Direction__c, Test_Mode__c
            FROM Communication_Log__c
            WHERE Job_Application__c = :appId
        ];
    }

    private static String statusOf(Id appId) {
        return [SELECT Status__c FROM Job_Application__c WHERE Id = :appId].Status__c;
    }

    @IsTest
    static void dueApplicationGetsAFirstFollowUpDraft() {
        makeTemplates();
        Job_Application__c app = makeDueApp();

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.due);
        Assert.areEqual(1, s.draftsCreated);
        Assert.areEqual(1, s.markedFollowUpDue);
        List<Communication_Log__c> logs = logsFor(app.Id);
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Follow-up 1', logs[0].Type__c);
        Assert.areEqual('Draft', logs[0].Status__c);
        Assert.areEqual('Outbound', logs[0].Direction__c);
        Assert.isTrue(logs[0].Test_Mode__c);
        Assert.isTrue(
            logs[0].Subject__c.startsWith('Following up: Salesforce Developer'),
            logs[0].Subject__c
        );
        Assert.isTrue(logs[0].Body__c.contains('Hi Asha'), logs[0].Body__c);
        Assert.areEqual('Follow-up Due', statusOf(app.Id));
    }

    @IsTest
    static void secondFollowUpUsesTheSecondTemplate() {
        makeTemplates();
        Job_Application__c app = makeApp('Follow-up Due', 1, Date.today(), true, false);

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.draftsCreated);
        List<Communication_Log__c> logs = logsFor(app.Id);
        Assert.areEqual('Follow-up 2', logs[0].Type__c);
        Assert.isTrue(logs[0].Subject__c.startsWith('Last follow-up'), logs[0].Subject__c);
        Assert.areEqual('Follow-up Due', statusOf(app.Id));
        Assert.areEqual(0, s.markedFollowUpDue, 'It was already Follow-up Due.');
    }

    @IsTest
    static void notDueDisabledMaxedOrRepliedAreIgnored() {
        makeTemplates();
        Job_Application__c notYet = makeApp('Applied', 0, Date.today().addDays(3), true, false);
        Job_Application__c switchedOff = makeApp('Applied', 0, Date.today().addDays(-1), false, false);
        Job_Application__c maxed = makeApp('Applied', 2, Date.today().addDays(-1), true, false);
        Job_Application__c replied = makeApp('Replied', 0, Date.today().addDays(-1), false, false);

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(0, s.due);
        for (Job_Application__c app : new List<Job_Application__c>{ notYet, switchedOff, maxed, replied }) {
            Assert.areEqual(0, logsFor(app.Id).size());
        }
    }

    @IsTest
    static void optedOutRecruiterIsSkippedWithNoDraft() {
        makeTemplates();
        Job_Application__c app = makeApp('Applied', 0, Date.today().addDays(-1), true, true);

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.due);
        Assert.areEqual(1, s.skipped);
        Assert.areEqual(0, s.draftsCreated);
        Assert.areEqual(0, logsFor(app.Id).size());
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void missingTemplateIsSkipped() {
        Job_Application__c app = makeDueApp();

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.skipped);
        Assert.areEqual(0, logsFor(app.Id).size());
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void runningTwiceRefreshesTheSameDraft() {
        makeTemplates();
        Job_Application__c app = makeDueApp();

        Test.startTest();
        FollowUpPlanner.Summary first = FollowUpPlanner.run();
        FollowUpPlanner.Summary second = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, first.draftsCreated);
        Assert.areEqual(0, second.draftsCreated);
        Assert.areEqual(1, second.draftsRefreshed);
        Assert.areEqual(1, logsFor(app.Id).size());
    }

    @IsTest
    static void aFollowUpAlreadySentBlocksANewDraft() {
        makeTemplates();
        Job_Application__c app = makeDueApp();
        insert new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Follow-up 1',
            Status__c = 'Sent',
            Sent_At__c = Datetime.now().addDays(-1),
            To_Email__c = 'asha@example.com',
            Idempotency_Key__c = 'old-send-key'
        );

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.skipped);
        Assert.areEqual(0, s.draftsCreated);
        Assert.areEqual(1, logsFor(app.Id).size());
    }

    @IsTest
    static void manyDueApplicationsAreHandledInOneRun() {
        makeTemplates();
        List<Job_Application__c> apps = new List<Job_Application__c>{
            makeDueApp(),
            makeDueApp(),
            makeDueApp()
        };

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(3, s.due);
        Assert.areEqual(3, s.draftsCreated);
        Assert.areEqual(3, s.markedFollowUpDue);
        for (Job_Application__c app : apps) {
            Assert.areEqual(1, logsFor(app.Id).size());
            Assert.areEqual('Follow-up Due', statusOf(app.Id));
        }
    }

    @IsTest
    static void oneRunHandlesAtMostTheCap() {
        makeTemplates();
        makeDueApp();
        makeDueApp();
        FollowUpPlanner.maxPerRun = 1;

        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.due);
        Assert.areEqual(1, s.draftsCreated);
    }

    @IsTest
    static void nothingDueIsQuiet() {
        Test.startTest();
        FollowUpPlanner.Summary s = FollowUpPlanner.run();
        Test.stopTest();

        Assert.areEqual(0, s.due);
        Assert.areEqual(0, s.draftsCreated);
    }
}
