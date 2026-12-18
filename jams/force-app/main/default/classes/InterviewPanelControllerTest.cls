@IsTest
private class InterviewPanelControllerTest {
    private static Job_Application__c makeApplication(String status) {
        Company__c company = new Company__c(Name = 'Panel Co');
        insert company;
        Job_Opening__c opening = new Job_Opening__c(Name = 'Panel Role', Company__c = company.Id);
        insert opening;
        Job_Application__c app = new Job_Application__c(
            Status__c = status,
            Company__c = company.Id,
            Job_Opening__c = opening.Id
        );
        if (status != 'Draft Prepared') {
            app.Applied_Date__c = Date.today().addDays(-3);
        }
        insert app;
        return app;
    }

    private static Interview__c makeInterview(Id appId, String round, String status, Datetime startsAt) {
        return new Interview__c(
            Job_Application__c = appId,
            Round__c = round,
            Status__c = status,
            Scheduled_At__c = startsAt
        );
    }

    @IsTest
    static void upcomingListsOnlyScheduledInterviewsSoonestFirst() {
        Job_Application__c app = makeApplication('Applied');
        insert new List<Interview__c>{
            makeInterview(app.Id, 'HR', 'Scheduled', System.now().addDays(5)),
            makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(1)),
            makeInterview(app.Id, 'Technical 1', 'Completed', System.now().addDays(-2)),
            makeInterview(app.Id, 'Managerial', 'Cancelled', System.now().addDays(3))
        };

        List<InterviewPanelController.Item> items = InterviewPanelController.getUpcoming();

        Assert.areEqual(2, items.size());
        Assert.areEqual('Screening', items[0].round);
        Assert.areEqual('HR', items[1].round);
        Assert.areEqual('Panel Co', items[0].company);
        Assert.areEqual('Panel Role', items[0].jobTitle);
        Assert.isFalse(items[0].needsOutcome);
    }

    @IsTest
    static void aScheduledInterviewInThePastNeedsAnOutcome() {
        Job_Application__c app = makeApplication('Applied');
        insert makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(-1));

        List<InterviewPanelController.Item> items = InterviewPanelController.getUpcoming();

        Assert.areEqual(1, items.size());
        Assert.isTrue(items[0].needsOutcome);
    }

    @IsTest
    static void longPrepNotesAreShortenedInThePreview() {
        Job_Application__c app = makeApplication('Applied');
        Interview__c record = makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(1));
        record.Prep_Notes__c = 'x'.repeat(400);
        insert record;

        List<InterviewPanelController.Item> items = InterviewPanelController.getUpcoming();

        Assert.areEqual(140, items[0].prepPreview.length());
    }

    @IsTest
    static void upcomingStopsAtTheRowLimit() {
        Job_Application__c app = makeApplication('Applied');
        insert new List<Interview__c>{
            makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(1)),
            makeInterview(app.Id, 'HR', 'Scheduled', System.now().addDays(2)),
            makeInterview(app.Id, 'Other', 'Scheduled', System.now().addDays(3))
        };
        InterviewPanelController.maxRows = 2;

        Assert.areEqual(2, InterviewPanelController.getUpcoming().size());
    }

    @IsTest
    static void summaryCountsTheTiles() {
        Job_Application__c app = makeApplication('Applied');
        Company__c offerCompany = new Company__c(Name = 'Offer Co');
        insert offerCompany;
        Job_Opening__c offerOpening = new Job_Opening__c(Name = 'Offer Role', Company__c = offerCompany.Id);
        insert offerOpening;
        insert new Job_Application__c(
            Status__c = 'Offer',
            Applied_Date__c = Date.today().addDays(-3),
            Company__c = offerCompany.Id,
            Job_Opening__c = offerOpening.Id
        );
        insert new List<Interview__c>{
            makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(2)),
            makeInterview(app.Id, 'HR', 'Scheduled', System.now().addDays(20)),
            makeInterview(app.Id, 'Technical 1', 'Scheduled', System.now().addDays(-1)),
            makeInterview(app.Id, 'Technical 1', 'Completed', System.now().addDays(-5)),
            makeInterview(app.Id, 'Managerial', 'Cancelled', System.now().addDays(1))
        };
        Company__c company = new Company__c(Name = 'Ref Co');
        insert company;
        insert new List<Referral__c>{
            new Referral__c(Name = 'Sample Person A', Company__c = company.Id, Status__c = 'Asked'),
            new Referral__c(Name = 'Sample Person B', Company__c = company.Id, Status__c = 'Submitted'),
            new Referral__c(Name = 'Sample Person C', Company__c = company.Id, Status__c = 'Declined')
        };

        InterviewPanelController.Summary summary = InterviewPanelController.getSummary();

        Assert.areEqual(1, summary.interviewsThisWeek);
        Assert.areEqual(1, summary.awaitingOutcome);
        Assert.areEqual(2, summary.referralsOpen);
        Assert.areEqual(1, summary.offers);
        Map<String, Integer> byRound = new Map<String, Integer>();
        for (InterviewPanelController.RoundCount count : summary.rounds) {
            byRound.put(count.round, count.total);
        }
        Assert.areEqual(2, byRound.get('Technical 1'));
        Assert.areEqual(1, byRound.get('Screening'));
        Assert.isFalse(byRound.containsKey('Managerial'));
    }

    @IsTest
    static void summaryIsEmptyWhenThereIsNothing() {
        InterviewPanelController.Summary summary = InterviewPanelController.getSummary();

        Assert.areEqual(0, summary.interviewsThisWeek);
        Assert.areEqual(0, summary.awaitingOutcome);
        Assert.areEqual(0, summary.referralsOpen);
        Assert.areEqual(0, summary.offers);
        Assert.isTrue(summary.rounds.isEmpty());
    }
}
