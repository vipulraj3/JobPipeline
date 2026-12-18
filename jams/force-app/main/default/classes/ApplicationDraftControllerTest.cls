@IsTest
private class ApplicationDraftControllerTest {
    private static Job_Opening__c makeOpening(
        String name,
        String status,
        Company__c company,
        Recruiter__c recruiter
    ) {
        Job_Opening__c opening = new Job_Opening__c(
            Name = name,
            Company__c = company.Id,
            Recruiter__c = recruiter.Id,
            Status__c = status
        );
        insert opening;
        return opening;
    }

    @IsTest
    static void createsDraftCopyingCompanyRecruiterAndDefaultResume() {
        Company__c company = new Company__c(Name = 'Draft Co');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(Name = 'Draft Recruiter', Company__c = company.Id);
        insert recruiter;
        Resume_Version__c resume = new Resume_Version__c(Name = 'Default CV', Is_Default__c = true);
        insert resume;
        Job_Opening__c opening = makeOpening('Draft Role', 'Shortlisted', company, recruiter);

        ApplicationDraftController.DraftResult outcome = ApplicationDraftController.createDrafts(
            new List<Id>{ opening.Id }
        );

        Assert.areEqual(1, outcome.created);
        Assert.areEqual(0, outcome.failed);
        Job_Application__c draft = [
            SELECT
                Status__c,
                Company__c,
                Recruiter__c,
                Resume_Version__c,
                Job_Opening__c,
                Applied_Date__c,
                Next_Follow_Up_Date__c,
                Automated_Follow_Up_Enabled__c
            FROM Job_Application__c
        ];
        Assert.areEqual('Draft Prepared', draft.Status__c);
        Assert.areEqual(opening.Id, draft.Job_Opening__c);
        Assert.areEqual(company.Id, draft.Company__c);
        Assert.areEqual(recruiter.Id, draft.Recruiter__c);
        Assert.areEqual(resume.Id, draft.Resume_Version__c);
        // A draft is not sent: no dates, no automation.
        Assert.isNull(draft.Applied_Date__c);
        Assert.isNull(draft.Next_Follow_Up_Date__c);
        Assert.isFalse(draft.Automated_Follow_Up_Enabled__c);
    }

    @IsTest
    static void skipsOpeningsThatAreNotShortlisted() {
        Company__c company = new Company__c(Name = 'Skip Co');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(Name = 'Skip Recruiter', Company__c = company.Id);
        insert recruiter;
        Job_Opening__c pending = makeOpening('Pending Role', 'Verification Pending', company, recruiter);
        Job_Opening__c shortlisted = makeOpening('Shortlisted Role', 'Shortlisted', company, recruiter);

        ApplicationDraftController.DraftResult outcome = ApplicationDraftController.createDrafts(
            new List<Id>{ pending.Id, shortlisted.Id }
        );

        Assert.areEqual(1, outcome.created);
        Assert.areEqual(1, outcome.notShortlisted);
        Assert.areEqual(1, [SELECT COUNT() FROM Job_Application__c]);
        Assert.areEqual(shortlisted.Id, [SELECT Job_Opening__c FROM Job_Application__c].Job_Opening__c);
    }

    @IsTest
    static void secondCallDoesNotCreateADuplicate() {
        Company__c company = new Company__c(Name = 'Dup Co');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(Name = 'Dup Recruiter', Company__c = company.Id);
        insert recruiter;
        Job_Opening__c opening = makeOpening('Dup Role', 'Shortlisted', company, recruiter);
        List<Id> ids = new List<Id>{ opening.Id };

        ApplicationDraftController.createDrafts(ids);
        ApplicationDraftController.DraftResult second = ApplicationDraftController.createDrafts(ids);

        Assert.areEqual(0, second.created);
        Assert.areEqual(1, second.alreadyHadApplication);
        Assert.areEqual(1, [SELECT COUNT() FROM Job_Application__c]);
    }

    @IsTest
    static void noDefaultResumeLeavesItBlank() {
        Company__c company = new Company__c(Name = 'NoCV Co');
        insert company;
        Recruiter__c recruiter = new Recruiter__c(Name = 'NoCV Recruiter', Company__c = company.Id);
        insert recruiter;
        insert new List<Resume_Version__c>{
            new Resume_Version__c(Name = 'CV A', Is_Default__c = true),
            new Resume_Version__c(Name = 'CV B', Is_Default__c = true)
        };
        Job_Opening__c opening = makeOpening('NoCV Role', 'Shortlisted', company, recruiter);

        ApplicationDraftController.createDrafts(new List<Id>{ opening.Id });

        Assert.isNull([SELECT Resume_Version__c FROM Job_Application__c].Resume_Version__c);
    }

    @IsTest
    static void unreachableIdCountsAsFailed() {
        Id missing = Id.valueOf(Job_Opening__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');

        ApplicationDraftController.DraftResult outcome = ApplicationDraftController.createDrafts(
            new List<Id>{ missing }
        );

        Assert.areEqual(0, outcome.created);
        Assert.areEqual(1, outcome.failed);
    }

    @IsTest
    static void rejectsEmptySelection() {
        String message;
        try {
            ApplicationDraftController.createDrafts(new List<Id>());
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }
        Assert.isNotNull(message);
        Assert.isTrue(message.contains('at least one'), message);
    }
}
