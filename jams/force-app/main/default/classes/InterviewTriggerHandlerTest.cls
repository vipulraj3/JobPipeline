@IsTest
private class InterviewTriggerHandlerTest {
    private static Job_Application__c application(String status) {
        Job_Application__c record = new Job_Application__c(Status__c = status);
        if (status != 'Draft Prepared') {
            record.Applied_Date__c = Date.today().addDays(-3);
        }
        return record;
    }

    private static Interview__c interview(Id applicationId, String status) {
        return new Interview__c(
            Job_Application__c = applicationId,
            Round__c = 'Screening',
            Status__c = status,
            Scheduled_At__c = System.now().addDays(2)
        );
    }

    private static String statusOf(Id applicationId) {
        return [SELECT Status__c FROM Job_Application__c WHERE Id = :applicationId].Status__c;
    }

    @IsTest
    static void scheduledInterviewMovesAnAppliedApplication() {
        Job_Application__c app = application('Applied');
        insert app;

        insert interview(app.Id, 'Scheduled');

        Assert.areEqual('Interview', statusOf(app.Id));
    }

    @IsTest
    static void followUpDueAndRepliedAlsoMove() {
        List<Job_Application__c> apps = new List<Job_Application__c>{
            application('Follow-up Due'),
            application('Replied')
        };
        insert apps;

        insert new List<Interview__c>{
            interview(apps[0].Id, 'Scheduled'),
            interview(apps[1].Id, 'Scheduled')
        };

        Assert.areEqual('Interview', statusOf(apps[0].Id));
        Assert.areEqual('Interview', statusOf(apps[1].Id));
    }

    @IsTest
    static void laterStatusesAreNeverMovedBackwards() {
        Job_Application__c offer = application('Offer');
        Job_Application__c rejected = application('Rejected');
        insert new List<Job_Application__c>{ offer, rejected };

        insert new List<Interview__c>{
            interview(offer.Id, 'Scheduled'),
            interview(rejected.Id, 'Scheduled')
        };

        Assert.areEqual('Offer', statusOf(offer.Id));
        Assert.areEqual('Rejected', statusOf(rejected.Id));
    }

    @IsTest
    static void draftApplicationIsLeftAlone() {
        Job_Application__c app = application('Draft Prepared');
        insert app;

        insert interview(app.Id, 'Scheduled');

        Assert.areEqual('Draft Prepared', statusOf(app.Id));
    }

    @IsTest
    static void cancelledInterviewDoesNothing() {
        Job_Application__c app = application('Applied');
        insert app;

        insert interview(app.Id, 'Cancelled');

        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void changingACancelledInterviewBackToScheduledMovesTheApplication() {
        Job_Application__c app = application('Applied');
        insert app;
        Interview__c record = interview(app.Id, 'Cancelled');
        insert record;
        Assert.areEqual('Applied', statusOf(app.Id));

        record.Status__c = 'Scheduled';
        update record;

        Assert.areEqual('Interview', statusOf(app.Id));
    }

    @IsTest
    static void aSecondInterviewOnTheSameApplicationIsFine() {
        Job_Application__c app = application('Applied');
        insert app;

        insert new List<Interview__c>{ interview(app.Id, 'Scheduled'), interview(app.Id, 'Scheduled') };

        Assert.areEqual('Interview', statusOf(app.Id));
    }

    @IsTest
    static void scheduledInterviewWithoutADateIsRejected() {
        Job_Application__c app = application('Applied');
        insert app;
        Interview__c record = interview(app.Id, 'Scheduled');
        record.Scheduled_At__c = null;

        Database.SaveResult result = Database.insert(record, false);

        Assert.isFalse(result.isSuccess());
        Assert.areEqual('Applied', statusOf(app.Id));
    }

    @IsTest
    static void aLargeBatchIsHandledInOneGo() {
        List<Job_Application__c> apps = new List<Job_Application__c>();
        for (Integer i = 0; i < 60; i++) {
            apps.add(application('Applied'));
        }
        insert apps;
        List<Interview__c> interviews = new List<Interview__c>();
        for (Job_Application__c app : apps) {
            interviews.add(interview(app.Id, 'Scheduled'));
        }

        insert interviews;

        Assert.areEqual(60, [SELECT COUNT() FROM Job_Application__c WHERE Status__c = 'Interview']);
    }
}
