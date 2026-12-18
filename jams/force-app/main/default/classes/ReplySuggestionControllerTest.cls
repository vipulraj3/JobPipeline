@IsTest
private class ReplySuggestionControllerTest {
    private static Job_Application__c makeApplication() {
        Job_Application__c app = new Job_Application__c(
            Status__c = 'Replied',
            Applied_Date__c = Date.today().addDays(-7)
        );
        insert app;
        return app;
    }

    private static Communication_Log__c makeReply(Id appId, String subject, Boolean testMode) {
        Communication_Log__c log = new Communication_Log__c(
            Job_Application__c = appId,
            Direction__c = 'Inbound',
            Type__c = 'Reply',
            Status__c = 'Received',
            Subject__c = subject,
            Sent_At__c = System.now(),
            Test_Mode__c = testMode
        );
        insert log;
        return log;
    }

    @IsTest
    static void listsOnlyInboundRepliesForThisApplication() {
        Job_Application__c app = makeApplication();
        makeReply(app.Id, 'Interview invitation', false);
        insert new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Draft'
        );
        Job_Application__c other = makeApplication();
        makeReply(other.Id, 'Unfortunately', false);

        List<ReplySuggestionController.Item> items = ReplySuggestionController.getSuggestions(app.Id);

        Assert.areEqual(1, items.size());
        Assert.areEqual('Interview invite', items[0].category);
        Assert.areEqual('New', items[0].status);
        Assert.isNull(items[0].suggestedApplicationStatus);
        Assert.areEqual(0, ReplySuggestionController.getSuggestions(null).size());
    }

    @IsTest
    static void acceptingARejectionCanSetTheApplicationStatus() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = makeReply(app.Id, 'Unfortunately we are not moving forward', false);

        ReplySuggestionController.Item item = ReplySuggestionController.accept(log.Id, true);

        Assert.areEqual('Accepted', item.status);
        Assert.areEqual('Rejected', [SELECT Status__c FROM Job_Application__c WHERE Id = :app.Id].Status__c);
    }

    @IsTest
    static void acceptingWithoutStatusLeavesTheApplicationAlone() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = makeReply(app.Id, 'Unfortunately we are not moving forward', false);

        ReplySuggestionController.accept(log.Id, false);

        Assert.areEqual('Replied', [SELECT Status__c FROM Job_Application__c WHERE Id = :app.Id].Status__c);
        Assert.areEqual(
            'Accepted',
            [SELECT Suggestion_Status__c FROM Communication_Log__c WHERE Id = :log.Id].Suggestion_Status__c
        );
    }

    @IsTest
    static void testModeRepliesNeverChangeTheApplication() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = makeReply(app.Id, 'Pleased to offer you this job offer', true);

        ReplySuggestionController.Item item = ReplySuggestionController.accept(log.Id, true);

        Assert.isNull(item.suggestedApplicationStatus);
        Assert.areEqual('Replied', [SELECT Status__c FROM Job_Application__c WHERE Id = :app.Id].Status__c);
    }

    @IsTest
    static void dismissMarksTheSuggestion() {
        Job_Application__c app = makeApplication();
        Communication_Log__c log = makeReply(app.Id, 'Interview invitation', false);

        ReplySuggestionController.Item item = ReplySuggestionController.dismiss(log.Id);

        Assert.areEqual('Dismissed', item.status);
    }

    @IsTest
    static void outboundOrMissingRecordsAreRejected() {
        Job_Application__c app = makeApplication();
        Communication_Log__c outbound = new Communication_Log__c(
            Job_Application__c = app.Id,
            Direction__c = 'Outbound',
            Type__c = 'Initial Application',
            Status__c = 'Draft'
        );
        insert outbound;

        try {
            ReplySuggestionController.accept(outbound.Id, true);
            Assert.fail('Expected an error for an outbound message.');
        } catch (AuraHandledException e) {
            Assert.areEqual('Only inbound replies have suggestions.', e.getMessage());
        }
        try {
            ReplySuggestionController.dismiss(null);
            Assert.fail('Expected an error for a missing id.');
        } catch (AuraHandledException e) {
            Assert.areEqual('Choose a reply first.', e.getMessage());
        }
    }
}
