@IsTest
private class CommunicationLogSuggesterTest {
    private static Job_Application__c makeApplication() {
        Job_Application__c app = new Job_Application__c(
            Status__c = 'Applied',
            Applied_Date__c = Date.today().addDays(-5)
        );
        insert app;
        return app;
    }

    private static Communication_Log__c inbound(Id appId, String subject) {
        return new Communication_Log__c(
            Job_Application__c = appId,
            Direction__c = 'Inbound',
            Type__c = 'Reply',
            Status__c = 'Received',
            Subject__c = subject,
            Sent_At__c = System.now()
        );
    }

    @IsTest
    static void inboundReplyGetsASuggestion() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = inbound(app.Id, 'Interview invitation');
        insert log;

        Communication_Log__c saved = [
            SELECT Suggested_Category__c, Suggestion_Status__c, Suggestion_Confidence__c, Suggestion_Reason__c
            FROM Communication_Log__c
            WHERE Id = :log.Id
        ];
        Assert.areEqual('Interview invite', saved.Suggested_Category__c);
        Assert.areEqual('New', saved.Suggestion_Status__c);
        Assert.isNotNull(saved.Suggestion_Confidence__c);
        Assert.isNotNull(saved.Suggestion_Reason__c);
    }

    @IsTest
    static void outboundMessagesAreLeftAlone() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Draft',
            Subject__c = 'Interview request'
        );
        insert log;

        Communication_Log__c saved = [
            SELECT Suggested_Category__c, Suggestion_Status__c
            FROM Communication_Log__c
            WHERE Id = :log.Id
        ];
        Assert.isNull(saved.Suggested_Category__c);
        Assert.isNull(saved.Suggestion_Status__c);
    }

    @IsTest
    static void changingTheSubjectReclassifies() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = inbound(app.Id, 'Hello');
        insert log;

        // Update only the subject: the master-detail link to the application can't be re-saved.
        update new Communication_Log__c(Id = log.Id, Subject__c = 'Unfortunately we are not moving forward');

        Communication_Log__c saved = [
            SELECT Suggested_Category__c
            FROM Communication_Log__c
            WHERE Id = :log.Id
        ];
        Assert.areEqual('Rejection', saved.Suggested_Category__c);
    }

    @IsTest
    static void aDecisionIsKeptWhenOtherFieldsChange() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = inbound(app.Id, 'Interview invitation');
        insert log;
        update new Communication_Log__c(Id = log.Id, Suggestion_Status__c = 'Dismissed');

        update new Communication_Log__c(Id = log.Id, Sent_At__c = System.now().addMinutes(-5));

        Communication_Log__c saved = [
            SELECT Suggestion_Status__c
            FROM Communication_Log__c
            WHERE Id = :log.Id
        ];
        Assert.areEqual('Dismissed', saved.Suggestion_Status__c);
    }

    @IsTest
    static void worksInBulk() {
        Job_Application__c app = makeApplication();
        List<Communication_Log__c> logs = new List<Communication_Log__c>();
        for (Integer i = 0; i < 200; i++) {
            logs.add(inbound(app.Id, 'Out of office ' + i));
        }
        Test.startTest();
        insert logs;
        Test.stopTest();

        Assert.areEqual(
            200,
            [SELECT COUNT() FROM Communication_Log__c WHERE Suggested_Category__c = 'Auto-reply']
        );
    }
}
