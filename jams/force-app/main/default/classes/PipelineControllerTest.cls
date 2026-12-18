@IsTest
private class PipelineControllerTest {
    @IsTest
    static void boardListsEveryPicklistStatusAndTheCards() {
        Company__c company = new Company__c(Name = 'Board Co');
        insert company;
        Job_Opening__c opening = new Job_Opening__c(Name = 'Board Role', Company__c = company.Id);
        insert opening;
        insert new Job_Application__c(
            Status__c = 'Draft Prepared',
            Company__c = company.Id,
            Job_Opening__c = opening.Id
        );

        PipelineController.Board board = PipelineController.getBoard();

        Integer expected = Job_Application__c.Status__c.getDescribe().getPicklistValues().size();
        Assert.areEqual(expected, board.statuses.size());
        Assert.isTrue(board.statuses.contains('Applied'));
        Assert.areEqual(1, board.cards.size());
        Assert.areEqual('Draft Prepared', board.cards[0].status);
        Assert.areEqual('Board Co', board.cards[0].company);
        Assert.areEqual('Board Role', board.cards[0].jobTitle);
        Assert.isFalse(board.truncated);
    }

    @IsTest
    static void boardTruncatesAtTheLimit() {
        insert new List<Job_Application__c>{
            new Job_Application__c(Status__c = 'Draft Prepared'),
            new Job_Application__c(Status__c = 'Draft Prepared'),
            new Job_Application__c(Status__c = 'Draft Prepared')
        };
        PipelineController.maxCards = 2;

        PipelineController.Board board = PipelineController.getBoard();

        Assert.areEqual(2, board.cards.size());
        Assert.isTrue(board.truncated);
        Assert.areEqual(2, board.limitUsed);
    }

    @IsTest
    static void movingToAppliedFillsTheFollowUpDates() {
        Job_Application__c application = new Job_Application__c(Status__c = 'Draft Prepared');
        insert application;

        PipelineController.Card card = PipelineController.moveCard(application.Id, 'Applied');

        Assert.areEqual('Applied', card.status);
        Assert.areEqual(Date.today(), card.appliedDate);
        Assert.isNotNull(card.nextFollowUpDate);
        Assert.isTrue(card.nextFollowUpDate > Date.today());
    }

    @IsTest
    static void movingToRepliedStopsFollowUps() {
        Job_Application__c application = new Job_Application__c(
            Status__c = 'Applied',
            Applied_Date__c = Date.today().addDays(-6)
        );
        insert application;

        PipelineController.Card card = PipelineController.moveCard(application.Id, 'Replied');

        Assert.areEqual('Replied', card.status);
        Assert.isNull(card.nextFollowUpDate);
        Job_Application__c saved = [
            SELECT Last_Reply_Date__c
            FROM Job_Application__c
            WHERE Id = :application.Id
        ];
        Assert.areEqual(Date.today(), saved.Last_Reply_Date__c);
    }

    @IsTest
    static void unknownOrBlankStatusIsRejected() {
        Job_Application__c application = new Job_Application__c(Status__c = 'Draft Prepared');
        insert application;

        for (String bad : new List<String>{ 'Nonsense', '', null }) {
            Boolean rejected = false;
            try {
                PipelineController.moveCard(application.Id, bad);
            } catch (AuraHandledException e) {
                rejected = true;
            }
            Assert.isTrue(rejected, 'Should reject status: ' + bad);
        }
        Assert.areEqual(
            'Draft Prepared',
            [SELECT Status__c FROM Job_Application__c WHERE Id = :application.Id].Status__c
        );
    }

    @IsTest
    static void missingApplicationIsRejected() {
        Id missing = Id.valueOf(Job_Application__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        String message;
        try {
            PipelineController.moveCard(missing, 'Applied');
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }
        Assert.isNotNull(message);
        Assert.isTrue(message.contains('not found'), message);
    }
}
