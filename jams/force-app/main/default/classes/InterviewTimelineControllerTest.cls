@IsTest
private class InterviewTimelineControllerTest {
    private static Job_Application__c makeApplication() {
        Job_Application__c app = new Job_Application__c(
            Status__c = 'Applied',
            Applied_Date__c = Date.today().addDays(-3)
        );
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
    static void timelineIsOrderedByDateAndCountsProgress() {
        Job_Application__c app = makeApplication();
        insert new List<Interview__c>{
            makeInterview(app.Id, 'HR', 'Scheduled', System.now().addDays(6)),
            makeInterview(app.Id, 'Screening', 'Completed', System.now().addDays(-4)),
            makeInterview(app.Id, 'Technical 1', 'Scheduled', System.now().addDays(2)),
            makeInterview(app.Id, 'Managerial', 'Cancelled', System.now().addDays(4))
        };

        InterviewTimelineController.Timeline timeline = InterviewTimelineController.getTimeline(app.Id);

        Assert.areEqual(4, timeline.items.size());
        Assert.areEqual('Screening', timeline.items[0].round);
        Assert.areEqual('Technical 1', timeline.items[1].round);
        Assert.areEqual('Managerial', timeline.items[2].round);
        Assert.areEqual('HR', timeline.items[3].round);
        Assert.areEqual(3, timeline.total);
        Assert.areEqual(1, timeline.completed);
    }

    @IsTest
    static void aPastScheduledInterviewNeedsAnOutcome() {
        Job_Application__c app = makeApplication();
        insert new List<Interview__c>{
            makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(-1)),
            makeInterview(app.Id, 'HR', 'Scheduled', System.now().addDays(3))
        };

        InterviewTimelineController.Timeline timeline = InterviewTimelineController.getTimeline(app.Id);

        Assert.isTrue(timeline.items[0].needsOutcome);
        Assert.isFalse(timeline.items[1].needsOutcome);
    }

    @IsTest
    static void onlyThisApplicationsInterviewsAreReturned() {
        Job_Application__c first = makeApplication();
        Company__c company = new Company__c(Name = 'Other Co');
        insert company;
        Job_Application__c second = new Job_Application__c(
            Status__c = 'Applied',
            Applied_Date__c = Date.today().addDays(-3),
            Company__c = company.Id
        );
        insert second;
        insert new List<Interview__c>{
            makeInterview(first.Id, 'Screening', 'Scheduled', System.now().addDays(1)),
            makeInterview(second.Id, 'HR', 'Scheduled', System.now().addDays(1))
        };

        Assert.areEqual(1, InterviewTimelineController.getTimeline(first.Id).items.size());
    }

    @IsTest
    static void noApplicationGivesAnEmptyTimeline() {
        InterviewTimelineController.Timeline timeline = InterviewTimelineController.getTimeline(null);

        Assert.isTrue(timeline.items.isEmpty());
        Assert.areEqual(0, timeline.total);
    }

    @IsTest
    static void recordingAnOutcomeCompletesTheInterview() {
        Job_Application__c app = makeApplication();
        Interview__c interview = makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(-1));
        insert interview;

        InterviewTimelineController.Item item = InterviewTimelineController.recordOutcome(
            interview.Id,
            'Positive',
            'Went well. Next round is technical.'
        );

        Assert.areEqual('Completed', item.status);
        Assert.areEqual('Positive', item.result);
        Assert.isFalse(item.needsOutcome);
        Interview__c saved = [
            SELECT Status__c, Result__c, Outcome_Notes__c, Round__c
            FROM Interview__c
            WHERE Id = :interview.Id
        ];
        Assert.areEqual('Completed', saved.Status__c);
        Assert.areEqual('Positive', saved.Result__c);
        Assert.areEqual('Went well. Next round is technical.', saved.Outcome_Notes__c);
        Assert.areEqual('Screening', saved.Round__c);
    }

    @IsTest
    static void aResultOtherThanPositiveOrNegativeIsRejected() {
        Job_Application__c app = makeApplication();
        Interview__c interview = makeInterview(app.Id, 'Screening', 'Scheduled', System.now().addDays(-1));
        insert interview;

        for (String bad : new List<String>{ 'Pending', 'Nonsense', '', null }) {
            Boolean rejected = false;
            try {
                InterviewTimelineController.recordOutcome(interview.Id, bad, 'notes');
            } catch (AuraHandledException e) {
                rejected = true;
            }
            Assert.isTrue(rejected, 'Should reject result: ' + bad);
        }
        Assert.areEqual('Scheduled', [SELECT Status__c FROM Interview__c WHERE Id = :interview.Id].Status__c);
    }

    @IsTest
    static void aCancelledInterviewCannotHaveAnOutcome() {
        Job_Application__c app = makeApplication();
        Interview__c interview = makeInterview(app.Id, 'Screening', 'Cancelled', System.now().addDays(1));
        insert interview;
        String message;

        try {
            InterviewTimelineController.recordOutcome(interview.Id, 'Positive', 'notes');
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }

        Assert.isNotNull(message);
        Assert.isTrue(message.contains('cancelled'), message);
    }

    @IsTest
    static void aMissingInterviewIsRejected() {
        Id missing = Id.valueOf(Interview__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        String message;

        try {
            InterviewTimelineController.recordOutcome(missing, 'Positive', 'notes');
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }

        Assert.isNotNull(message);
        Assert.isTrue(message.contains('not found'), message);
    }
}
