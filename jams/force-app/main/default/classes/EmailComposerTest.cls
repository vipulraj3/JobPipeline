@IsTest
private class EmailComposerTest {
    private static Recruiter__c makeRecruiter(String email, Boolean verified, Boolean optOut) {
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
        return recruiter;
    }

    private static Integer openingCount = 0;

    private static Job_Application__c makeApplication(Recruiter__c recruiter) {
        openingCount++;
        // A second opening in one test needs a different name, or the duplicate check refuses it.
        String openingName = openingCount == 1
            ? 'Salesforce Developer'
            : 'Salesforce Developer ' + openingCount;
        Job_Opening__c opening = new Job_Opening__c(
            Name = openingName,
            Company__c = recruiter.Company__c,
            Recruiter__c = recruiter.Id,
            Status__c = 'Shortlisted'
        );
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = recruiter.Company__c,
            Recruiter__c = recruiter.Id,
            Status__c = 'Draft Prepared'
        );
        insert app;
        return app;
    }

    private static Email_Template__c makeTemplate(String type, String subject, String body) {
        Email_Template__c t = new Email_Template__c(
            Name = type + ' template',
            Template_Type__c = type,
            Subject__c = subject,
            Body__c = body,
            Active__c = true
        );
        insert t;
        return t;
    }

    private static final String SUBJECT = 'Application for {{Job_Title}} at {{Company}}';
    private static final String BODY = 'Hello {{Recruiter_First_Name}}, from {{Candidate_Name}}.';

    @IsTest
    static void filledPreviewIsReady() {
        Job_Application__c app = makeApplication(makeRecruiter('asha@example.com', true, false));
        makeTemplate('Initial Application', SUBJECT, BODY);

        EmailComposer.Preview p = EmailComposer.preview(app.Id, 'Initial Application');

        Assert.isTrue(p.ready, 'Preview not ready. Problem: ' + p.problem);
        Assert.areEqual('Application for Salesforce Developer at Acme', p.subject);
        Assert.areEqual('Hello Asha, from ' + UserInfo.getName() + '.', p.body);
        Assert.areEqual('asha@example.com', p.recipient);
        Assert.isNull(p.problem);
        Assert.areEqual(1, p.notes.size());
    }

    @IsTest
    static void optedOutRecruiterIsRefused() {
        Job_Application__c app = makeApplication(makeRecruiter('asha@example.com', true, true));
        makeTemplate('Initial Application', SUBJECT, BODY);
        EmailComposer.Preview p = EmailComposer.preview(app.Id, 'Initial Application');
        Assert.isFalse(p.ready);
        Assert.isTrue(p.problem.contains('opted out'));
        Assert.isNull(p.recipient);
    }

    @IsTest
    static void unverifiedOrMissingEmailIsRefused() {
        Job_Application__c unverified = makeApplication(makeRecruiter('asha@example.com', false, false));
        makeTemplate('Initial Application', SUBJECT, BODY);
        Assert.isTrue(
            EmailComposer.preview(unverified.Id, 'Initial Application').problem.contains('not verified')
        );

        Job_Application__c noEmail = makeApplication(makeRecruiter(null, false, false));
        Assert.isTrue(EmailComposer.preview(noEmail.Id, 'Initial Application').problem.contains('no email'));
    }

    @IsTest
    static void applicationWithoutRecruiterIsRefused() {
        Company__c company = new Company__c(Name = 'Solo Co');
        insert company;
        Job_Application__c app = new Job_Application__c(
            Company__c = company.Id,
            Status__c = 'Draft Prepared'
        );
        insert app;
        makeTemplate('Initial Application', SUBJECT, BODY);
        Assert.isTrue(EmailComposer.preview(app.Id, 'Initial Application').problem.contains('no recruiter'));
    }

    @IsTest
    static void missingTemplateIsRefused() {
        Job_Application__c app = makeApplication(makeRecruiter('asha@example.com', true, false));
        EmailComposer.Preview p = EmailComposer.preview(app.Id, 'Follow-up 1');
        Assert.isFalse(p.ready);
        Assert.isTrue(p.problem.contains('no active'));
    }

    @IsTest
    static void unknownPlaceholderIsRefused() {
        Job_Application__c app = makeApplication(makeRecruiter('asha@example.com', true, false));
        makeTemplate('Initial Application', SUBJECT, 'Hello {{Favourite_Colour}}');
        EmailComposer.Preview p = EmailComposer.preview(app.Id, 'Initial Application');
        Assert.isFalse(p.ready);
        Assert.isTrue(p.problem.contains('Favourite_Colour'));
    }

    @IsTest
    static void newestActiveTemplateWins() {
        Job_Application__c app = makeApplication(makeRecruiter('asha@example.com', true, false));
        Email_Template__c older = makeTemplate('Initial Application', 'Old {{Company}}', BODY);
        // Two inserts in one moment share a timestamp, so make the older one clearly older.
        Test.setCreatedDate(older.Id, Datetime.now().addDays(-1));
        makeTemplate('Initial Application', 'New {{Company}}', BODY);
        Assert.areEqual('New Acme', EmailComposer.preview(app.Id, 'Initial Application').subject);
    }

    @IsTest
    static void badInputIsRefused() {
        Assert.isFalse(EmailComposer.preview(null, 'Initial Application').ready);
        Assert.isFalse(EmailComposer.preview(UserInfo.getUserId(), '').ready);
    }
}
