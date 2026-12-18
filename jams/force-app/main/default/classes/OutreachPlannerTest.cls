@IsTest
private class OutreachPlannerTest {
    private static List<String> sentBodies = new List<String>();

    private class GmailMock implements HttpCalloutMock {
        private final Integer status;
        GmailMock(Integer status) {
            this.status = status;
        }
        public HttpResponse respond(HttpRequest req) {
            sentBodies.add(req.getBody());
            HttpResponse res = new HttpResponse();
            res.setStatusCode(status);
            res.setBody(status == 200 ? '{"id":"m1","threadId":"t1"}' : '{}');
            return res;
        }
    }

    private static void switches(Boolean automation, Boolean enabled, Boolean real, Integer dailyLimit) {
        JamsSettings.testOverride = new JAMS_Setting__mdt(
            Automation_Enabled__c = automation,
            Test_Mode__c = true,
            Daily_Send_Cap__c = 20
        );
        OutreachConfig.testOverride = new Outreach_Setting__c(
            Enabled__c = enabled,
            Send_To_Real_Recipients__c = real,
            Daily_Limit__c = dailyLimit,
            Min_Score__c = 70,
            Follow_Up_Working_Days__c = 3
        );
        Test.setMock(HttpCalloutMock.class, new GmailMock(200));
    }

    private static Resume_Version__c resumeWithPdf() {
        Resume_Version__c resume = new Resume_Version__c(Name = 'Outreach CV', Is_Default__c = true);
        insert resume;
        ContentVersion version = new ContentVersion(
            Title = 'Vipul_CV',
            PathOnClient = 'Vipul_CV.pdf',
            VersionData = Blob.valueOf('%PDF-1.4 test')
        );
        insert version;
        Id documentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id]
        .ContentDocumentId;
        insert new ContentDocumentLink(
            LinkedEntityId = resume.Id,
            ContentDocumentId = documentId,
            ShareType = 'V'
        );
        return resume;
    }

    private static void templates() {
        insert new List<Email_Template__c>{
            new Email_Template__c(
                Name = 'Intro',
                Template_Type__c = 'Initial Application',
                Active__c = true,
                Subject__c = 'Application for {{Job_Title}}',
                Body__c = 'Hi {{Recruiter_First_Name}}, I am applying.'
            ),
            new Email_Template__c(
                Name = 'F1',
                Template_Type__c = 'Follow-up 1',
                Active__c = true,
                Subject__c = 'Following up',
                Body__c = 'Hi {{Recruiter_First_Name}}, a quick follow-up.'
            )
        };
    }

    private static Recruiter__c manager(String name, String email, String companyName) {
        Company__c company = new Company__c(Name = companyName);
        insert company;
        Recruiter__c r = new Recruiter__c(
            Name = name,
            Email__c = email,
            Company__c = company.Id,
            Email_Verified__c = true,
            Email_Source__c = 'Other'
        );
        insert r;
        return r;
    }

    private static Job_Opening__c opening(String title, String companyName, Integer score) {
        Company__c company = new Company__c(Name = companyName);
        insert company;
        Job_Opening__c o = new Job_Opening__c(
            Name = title,
            Company__c = company.Id,
            Location__c = 'Pune',
            Match_Score__c = score
        );
        insert o;
        return o;
    }

    private static void standardData() {
        resumeWithPdf();
        templates();
        manager('Neha Sharma', 'neha@infosys.example.com', 'Infosys');
        opening('Salesforce Developer', 'Infosys Limited', 85);
        opening('Salesforce Admin', 'Infosys Ltd', 90); // same company: only one email per run
        opening('Apex Developer', 'Nobody Corp', 95); // no manager known
        manager('Ravi Kumar', 'ravi@lowco.example.com', 'LowCo');
        opening('Salesforce Intern', 'LowCo', 50); // below the minimum score
    }

    @IsTest
    static void sendsOneRealEmailWithResumeAndMarksTheApplicationApplied() {
        switches(true, true, true, 10);
        standardData();
        Test.setMock(HttpCalloutMock.class, new GmailMock(200));

        Test.startTest();
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.emailsQueued, s.message);
        Job_Application__c app = [
            SELECT
                Status__c,
                Applied_Date__c,
                Next_Follow_Up_Date__c,
                Outreach__c,
                Job_Opening__r.Name,
                Automated_Follow_Up_Enabled__c,
                Resume_Version__c
            FROM Job_Application__c
        ];
        Assert.areEqual('Salesforce Admin', app.Job_Opening__r.Name, 'Highest score at that company first.');
        Assert.areEqual('Applied', app.Status__c);
        Assert.areEqual(Date.today(), app.Applied_Date__c);
        Assert.areEqual(BusinessDayCalculator.addBusinessDays(Date.today(), 3), app.Next_Follow_Up_Date__c);
        Assert.isTrue(app.Outreach__c);
        Assert.isFalse(
            app.Automated_Follow_Up_Enabled__c,
            'The follow-up drafts job must not also follow up.'
        );
        Assert.isNotNull(app.Resume_Version__c);

        Communication_Log__c log = [
            SELECT Status__c, To_Email__c, Test_Mode__c, Subject__c, Gmail_Thread_Id__c
            FROM Communication_Log__c
        ];
        Assert.areEqual('Sent', log.Status__c);
        Assert.areEqual('neha@infosys.example.com', log.To_Email__c);
        Assert.isFalse(log.Test_Mode__c);
        Assert.areEqual('Application for Salesforce Admin', log.Subject__c);
        Assert.areEqual('t1', log.Gmail_Thread_Id__c);
        Assert.areEqual(1, sentBodies.size());
        String raw = (String) ((Map<String, Object>) JSON.deserializeUntyped(sentBodies[0])).get('raw');
        Assert.isNotNull(raw);
    }

    @IsTest
    static void trialModeSendsToTheTestRecipient() {
        switches(true, true, false, 10);
        insert new JAMS_Test_Setting__c(
            SetupOwnerId = UserInfo.getOrganizationId(),
            Test_Recipient__c = 'me@example.com'
        );
        standardData();
        Test.setMock(HttpCalloutMock.class, new GmailMock(200));

        Test.startTest();
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Test.stopTest();

        Assert.isTrue(s.message.contains('trial mode'), s.message);
        Communication_Log__c log = [
            SELECT To_Email__c, Intended_Recipient__c, Test_Mode__c, Status__c
            FROM Communication_Log__c
        ];
        Assert.areEqual('me@example.com', log.To_Email__c);
        Assert.areEqual('neha@infosys.example.com', log.Intended_Recipient__c);
        Assert.isTrue(log.Test_Mode__c);
        Assert.areEqual('Sent', log.Status__c);
    }

    @IsTest
    static void trialModeWithoutATestRecipientPlansNothing() {
        switches(true, true, false, 10);
        standardData();
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Assert.isTrue(s.message.contains('test recipient'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Application__c]);
    }

    @IsTest
    static void nothingHappensWhileSwitchedOff() {
        standardData();
        switches(false, true, true, 10);
        Assert.isTrue(OutreachPlanner.run().message.contains('Automation is off'));
        switches(true, false, true, 10);
        Assert.isTrue(OutreachPlanner.run().message.contains('Outreach is off'));
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Application__c]);
        Assert.areEqual(0, [SELECT COUNT() FROM Communication_Log__c]);
    }

    @IsTest
    static void respectsTheDailyLimitAndOneEmailPerManager() {
        switches(true, true, true, 1);
        standardData();
        manager('Arjun Rao', 'arjun@tcs.example.com', 'TCS');
        opening('Salesforce Developer', 'TCS', 80);

        OutreachPlanner.Summary s = OutreachPlanner.run();
        Assert.areEqual(1, s.emailsQueued, 'Daily limit 1.');
        Assert.areEqual(0, OutreachPlanner.remainingBudget());
        Assert.isTrue(OutreachPlanner.run().message.contains('limit is used up'));
    }

    @IsTest
    static void aManagerContactedRecentlyIsNotEmailedAgain() {
        switches(true, true, true, 10);
        standardData();
        OutreachPlanner.Summary first = OutreachPlanner.run();
        Assert.areEqual(1, first.emailsQueued);
        opening('Lightning Developer', 'Infosys', 99);
        OutreachPlanner.Summary second = OutreachPlanner.run();
        Assert.areEqual(0, second.emailsQueued, 'Neha was emailed in the last 30 days.');
    }

    @IsTest
    static void optedOutManagersAndMissingResumeOrTemplateStopNewEmails() {
        switches(true, true, true, 10);
        templates();
        Recruiter__c r = manager('Neha Sharma', 'neha@infosys.example.com', 'Infosys');
        opening('Salesforce Developer', 'Infosys', 85);

        OutreachPlanner.Summary noResume = OutreachPlanner.run();
        Assert.isTrue(noResume.message.contains('No default resume'), noResume.message);

        resumeWithPdf();
        update new Recruiter__c(Id = r.Id, Opt_Out__c = true);
        Assert.areEqual(0, OutreachPlanner.run().emailsQueued, 'Opted-out managers are never emailed.');
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Application__c]);
    }

    @IsTest
    static void noInitialTemplateMeansNoNewEmails() {
        switches(true, true, true, 10);
        resumeWithPdf();
        manager('Neha Sharma', 'neha@infosys.example.com', 'Infosys');
        opening('Salesforce Developer', 'Infosys', 85);
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Assert.isTrue(s.message.contains('Initial Application'), s.message);
        Assert.areEqual(0, [SELECT COUNT() FROM Job_Application__c]);
    }

    private static Job_Application__c waitingApplication(Boolean replied) {
        Recruiter__c r = manager('Neha Sharma', 'neha@infosys.example.com', 'Infosys');
        Job_Opening__c o = opening('Salesforce Developer', 'Infosys', 85);
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = o.Id,
            Recruiter__c = r.Id,
            Channel__c = 'Email',
            Status__c = 'Applied',
            Applied_Date__c = Date.today().addDays(-5),
            Next_Follow_Up_Date__c = Date.today().addDays(-1),
            Outreach__c = true,
            Automated_Follow_Up_Enabled__c = false,
            Last_Reply_Date__c = replied ? Date.today() : null
        );
        insert app;
        insert new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Sent',
            Subject__c = 'Application for Salesforce Developer',
            Body__c = 'Hi',
            To_Email__c = 'neha@infosys.example.com',
            Sent_At__c = Datetime.now().addDays(-5),
            Gmail_Thread_Id__c = 'thread-9',
            Rfc822_Message_Id__c = '<first@jams.example.com>',
            Idempotency_Key__c = 'seed:' + app.Id
        );
        return app;
    }

    @IsTest
    static void sendsOneFollowUpInTheSameThread() {
        switches(true, true, true, 10);
        templates();
        Job_Application__c app = waitingApplication(false);
        Test.setMock(HttpCalloutMock.class, new GmailMock(200));

        Test.startTest();
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Test.stopTest();

        Assert.areEqual(1, s.followUpsQueued, s.message);
        Communication_Log__c f = [
            SELECT Subject__c, Status__c, To_Email__c
            FROM Communication_Log__c
            WHERE Type__c = 'Follow-up 1'
        ];
        Assert.areEqual('Re: Application for Salesforce Developer', f.Subject__c);
        Assert.areEqual('Sent', f.Status__c);
        Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(sentBodies[0]);
        Assert.areEqual('thread-9', payload.get('threadId'));
        Job_Application__c after = [
            SELECT Follow_Up_Count__c, Next_Follow_Up_Date__c
            FROM Job_Application__c
            WHERE Id = :app.Id
        ];
        Assert.areEqual(1, after.Follow_Up_Count__c);
        Assert.isNull(after.Next_Follow_Up_Date__c, 'Only one follow-up.');

        Assert.areEqual(0, OutreachPlanner.run().followUpsQueued, 'Never a second follow-up.');
    }

    @IsTest
    static void aReplyStopsTheFollowUp() {
        switches(true, true, true, 10);
        templates();
        waitingApplication(true);
        Assert.areEqual(0, OutreachPlanner.run().followUpsQueued);
    }

    @IsTest
    static void aMissingFollowUpTemplateIsReported() {
        switches(true, true, true, 10);
        waitingApplication(false);
        OutreachPlanner.Summary s = OutreachPlanner.run();
        Assert.isTrue(s.message.contains('Follow-up 1'), s.message);
    }

    private static Communication_Log__c approvedLog(Boolean trial) {
        Job_Application__c app = waitingApplication(false);
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Follow-up 1',
            Status__c = 'Approved',
            Subject__c = 'Re: x',
            Body__c = 'Hi',
            To_Email__c = 'neha@infosys.example.com',
            Test_Mode__c = trial,
            Idempotency_Key__c = 'approved:' + app.Id
        );
        insert log;
        return log;
    }

    @IsTest
    static void switchingOffBeforeTheSendStopsIt() {
        switches(true, true, true, 10);
        Communication_Log__c log = approvedLog(false);
        switches(true, true, false, 10); // real sending turned off
        OutreachSender.send(log.Id);
        Assert.areEqual('Failed', [SELECT Status__c FROM Communication_Log__c WHERE Id = :log.Id].Status__c);

        Communication_Log__c second = new Communication_Log__c(
            Job_Application__c = log.Job_Application__c,
            Direction__c = 'Outbound',
            Type__c = 'Note',
            Status__c = 'Approved',
            Subject__c = 'x',
            Body__c = 'y',
            To_Email__c = 'a@example.com',
            Test_Mode__c = true,
            Idempotency_Key__c = 'k2'
        );
        insert second;
        switches(true, false, true, 10); // outreach turned off
        OutreachSender.send(second.Id);
        Assert.areEqual(
            'Failed',
            [SELECT Status__c FROM Communication_Log__c WHERE Id = :second.Id].Status__c
        );
        Assert.isTrue(sentBodies.isEmpty(), 'Nothing reached Gmail.');
    }

    @IsTest
    static void unclearAndRefusedResultsAreRecorded() {
        switches(true, true, true, 10);
        Communication_Log__c log = approvedLog(false);
        Test.setMock(HttpCalloutMock.class, new GmailMock(503));
        Test.startTest();
        OutreachSender.send(log.Id);
        Test.stopTest();
        Assert.areEqual(
            'Needs Review',
            [SELECT Status__c FROM Communication_Log__c WHERE Id = :log.Id].Status__c
        );
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Level__c = 'Warning']);
    }

    @IsTest
    static void aRefusedSendIsFailed() {
        switches(true, true, true, 10);
        Communication_Log__c log = approvedLog(false);
        Test.setMock(HttpCalloutMock.class, new GmailMock(400));
        Test.startTest();
        OutreachSender.send(log.Id);
        Test.stopTest();
        Assert.areEqual('Failed', [SELECT Status__c FROM Communication_Log__c WHERE Id = :log.Id].Status__c);
    }

    @IsTest
    static void companyNamesAreMatchedLoosely() {
        Assert.isTrue(OutreachConfig.sameCompany('Infosys Limited', 'INFOSYS'));
        Assert.isTrue(OutreachConfig.sameCompany('Acme Pvt. Ltd.', 'acme'));
        Assert.isFalse(OutreachConfig.sameCompany('Infosys', 'Infosys BPM'));
        Assert.isFalse(OutreachConfig.sameCompany(null, 'x'));
        OutreachConfig.testOverride = new Outreach_Setting__c(Daily_Limit__c = 500, Min_Score__c = null);
        Assert.areEqual(20, OutreachConfig.dailyLimit(), 'Never above 20.');
        Assert.areEqual(70, OutreachConfig.minScore());
        Assert.areEqual(3, OutreachConfig.followUpDays());
    }

    @IsTest
    static void aFailedSendIsLoggedAndDoesNotStrandTheBatch() {
        Recruiter__c r = manager('Neha Sharma', 'neha@infosys.example.com', 'Infosys');
        Job_Opening__c o = opening('Salesforce Developer', 'Infosys Also', 80);
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = o.Id,
            Recruiter__c = r.Id,
            Channel__c = 'Email',
            Status__c = 'Draft Prepared',
            Outreach__c = true
        );
        insert app;
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = OutreachPlanner.INITIAL,
            Status__c = 'Approved',
            Subject__c = 's',
            Body__c = 'b',
            To_Email__c = 'test@example.com',
            Test_Mode__c = true,
            Idempotency_Key__c = 'sendjob:' + app.Id
        );
        insert log;

        OutreachSendJob.forceFailure = true;
        Test.startTest();
        new OutreachSendJob(new List<Id>{ log.Id, log.Id }).execute(null);
        Test.stopTest();
        OutreachSendJob.forceFailure = false;

        List<Integration_Log__c> logged = [
            SELECT Message__c, Level__c, Correlation_Id__c
            FROM Integration_Log__c
            WHERE Source__c = 'Gmail Send' AND Level__c = 'Error'
        ];
        Assert.areEqual(1, logged.size(), 'The failure is recorded against its own log id.');
        Assert.isTrue(logged[0].Message__c.contains('simulated send failure'), logged[0].Message__c);
        Assert.areEqual(String.valueOf(log.Id), logged[0].Correlation_Id__c);
        // The email was never sent, so it must not be left claiming otherwise.
        Assert.areEqual(
            'Approved',
            [SELECT Status__c FROM Communication_Log__c WHERE Id = :log.Id].Status__c
        );
    }

    @IsTest
    static void anEmptyBatchDoesNothing() {
        Test.startTest();
        new OutreachSendJob(null).execute(null);
        new OutreachSendJob(new List<Id>()).execute(null);
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Integration_Log__c]);
    }

    @IsTest
    static void theSendJobSendsTheFirstAndKeepsTheRest() {
        switches(true, true, true, 10);
        Communication_Log__c log = approvedLog(false);
        Communication_Log__c other = new Communication_Log__c(
            Job_Application__c = log.Job_Application__c,
            Direction__c = 'Outbound',
            Type__c = 'Note',
            Status__c = 'Approved',
            Subject__c = 'x',
            Body__c = 'y',
            To_Email__c = 'a@example.com',
            Test_Mode__c = true,
            Idempotency_Key__c = 'k3'
        );
        insert other;
        Test.startTest();
        new OutreachSendJob(null).execute(null);
        new OutreachSendJob(new List<Id>{ log.Id, other.Id }).execute(null);
        Test.stopTest();
        Assert.areEqual('Sent', [SELECT Status__c FROM Communication_Log__c WHERE Id = :log.Id].Status__c);
        Assert.areEqual(
            'Approved',
            [SELECT Status__c FROM Communication_Log__c WHERE Id = :other.Id].Status__c,
            'Each job sends one email; the rest go to the next job.'
        );
    }
}
