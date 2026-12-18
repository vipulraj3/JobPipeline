@IsTest
private class EmailDraftServiceTest {
    private static Job_Application__c makeApplication(String email, Boolean verified, Boolean optOut) {
        Company__c company = new Company__c(Name = 'Acme');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(
            Name = 'Asha Rao',
            Company__c = company.Id,
            Email__c = email,
            Email_Verified__c = verified,
            Opt_Out__c = optOut,
            Email_Source__c = verified ? 'Job post' : null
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
            Status__c = 'Draft Prepared'
        );
        insert app;
        return app;
    }

    private static void makeTemplate(String subject) {
        insert new Email_Template__c(
            Name = 'Initial',
            Template_Type__c = 'Initial Application',
            Subject__c = subject,
            Body__c = 'Hello {{Recruiter_First_Name}}, from {{Candidate_Name}}.',
            Active__c = true
        );
    }

    private static List<Communication_Log__c> logsFor(Id appId) {
        return [
            SELECT Id, Status__c, Subject__c, Body__c, To_Email__c, Direction__c, Type__c, Test_Mode__c
            FROM Communication_Log__c
            WHERE Job_Application__c = :appId
        ];
    }

    @IsTest
    static void savesADraftAndSendsNothing() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);
        makeTemplate('Application for {{Job_Title}} at {{Company}}');

        EmailDraftService.DraftResult r = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isTrue(r.saved, 'Not saved. Message: ' + r.message);
        Assert.isFalse(r.refreshed);
        List<Communication_Log__c> logs = logsFor(app.Id);
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Draft', logs[0].Status__c);
        Assert.areEqual('Outbound', logs[0].Direction__c);
        Assert.areEqual('Initial Application', logs[0].Type__c);
        Assert.areEqual('Application for Salesforce Developer at Acme', logs[0].Subject__c);
        Assert.areEqual('asha@example.com', logs[0].To_Email__c);
        Assert.isTrue(logs[0].Test_Mode__c, 'Test mode must be on by default.');
        Assert.areEqual(logs[0].Id, r.logId);
    }

    @IsTest
    static void secondSaveRefreshesTheSameDraft() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);
        makeTemplate('Hi {{Company}}');
        EmailDraftService.DraftResult first = EmailDraftService.saveDraft(app.Id, 'Initial Application');
        Assert.isTrue(first.saved, 'First save failed: ' + first.message);

        Email_Template__c template = [SELECT Id FROM Email_Template__c LIMIT 1];
        template.Subject__c = 'Changed {{Company}}';
        update template;
        EmailDraftService.DraftResult second = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isTrue(second.saved, 'Second save failed: ' + second.message);
        Assert.isTrue(second.refreshed);
        Assert.areEqual(first.logId, second.logId);
        List<Communication_Log__c> logs = logsFor(app.Id);
        Assert.areEqual(1, logs.size());
        Assert.areEqual('Changed Acme', logs[0].Subject__c);
    }

    @IsTest
    static void alreadyApprovedOrSentBlocksANewDraft() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);
        makeTemplate('Hi {{Company}}');
        EmailDraftService.DraftResult first = EmailDraftService.saveDraft(app.Id, 'Initial Application');
        Communication_Log__c log = new Communication_Log__c(Id = first.logId, Status__c = 'Approved');
        update log;

        EmailDraftService.DraftResult second = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isFalse(second.saved);
        Assert.isTrue(String.valueOf(second.message).contains('Approved'), 'Message: ' + second.message);
        Assert.areEqual(1, logsFor(app.Id).size());
    }

    @IsTest
    static void aFailedEmailDoesNotBlockANewDraft() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);
        makeTemplate('Hi {{Company}}');
        EmailDraftService.DraftResult first = EmailDraftService.saveDraft(app.Id, 'Initial Application');
        Communication_Log__c log = new Communication_Log__c(Id = first.logId, Status__c = 'Failed');
        update log;

        EmailDraftService.DraftResult second = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isTrue(second.saved, 'Message: ' + second.message);
        Assert.areNotEqual(first.logId, second.logId);
        Assert.areEqual(2, logsFor(app.Id).size());
    }

    @IsTest
    static void refusedPreviewSavesNothing() {
        Job_Application__c optedOut = makeApplication('asha@example.com', true, true);
        makeTemplate('Hi {{Company}}');

        EmailDraftService.DraftResult r = EmailDraftService.saveDraft(optedOut.Id, 'Initial Application');

        Assert.isFalse(r.saved);
        Assert.isNotNull(r.message);
        Assert.areEqual(0, logsFor(optedOut.Id).size());
    }

    @IsTest
    static void missingTemplateSavesNothing() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);

        EmailDraftService.DraftResult r = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isFalse(r.saved);
        Assert.areEqual(0, logsFor(app.Id).size());
    }

    @IsTest
    static void tooLongSubjectIsRefused() {
        Job_Application__c app = makeApplication('asha@example.com', true, false);
        // Four copies of a 70 character company name fill to more than 255 characters.
        makeTemplate('{{Company}} {{Company}} {{Company}} {{Company}}');
        Company__c company = [SELECT Id FROM Company__c LIMIT 1];
        company.Name = 'C'.repeat(70);
        update company;

        EmailDraftService.DraftResult r = EmailDraftService.saveDraft(app.Id, 'Initial Application');

        Assert.isFalse(r.saved, 'A subject over 255 characters must be refused. Message: ' + r.message);
        Assert.areEqual(0, logsFor(app.Id).size());
    }
}
