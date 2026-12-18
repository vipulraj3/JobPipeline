@IsTest
private class ReferralBoardControllerTest {
    private static Company__c makeCompany(String name) {
        Company__c company = new Company__c(Name = name);
        insert company;
        return company;
    }

    @IsTest
    static void boardListsEveryPicklistStatusAndTheCards() {
        Company__c company = makeCompany('Board Co');
        Job_Opening__c opening = new Job_Opening__c(Name = 'Board Role', Company__c = company.Id);
        insert opening;
        insert new Referral__c(
            Name = 'Sample Person',
            Company__c = company.Id,
            Job_Opening__c = opening.Id,
            Status__c = 'Asked',
            Relationship__c = 'Alumni',
            Date_Asked__c = Date.today()
        );

        ReferralBoardController.Board board = ReferralBoardController.getBoard();

        Integer expected = Referral__c.Status__c.getDescribe().getPicklistValues().size();
        Assert.areEqual(expected, board.statuses.size());
        Assert.isTrue(board.statuses.contains('Submitted'));
        Assert.areEqual(1, board.cards.size());
        Assert.areEqual('Sample Person', board.cards[0].name);
        Assert.areEqual('Asked', board.cards[0].status);
        Assert.areEqual('Alumni', board.cards[0].relationship);
        Assert.areEqual('Board Co', board.cards[0].company);
        Assert.areEqual('Board Role', board.cards[0].jobTitle);
        Assert.isFalse(board.truncated);
    }

    @IsTest
    static void boardTruncatesAtTheLimit() {
        Company__c company = makeCompany('Limit Co');
        insert new List<Referral__c>{
            new Referral__c(Name = 'Person A', Company__c = company.Id),
            new Referral__c(Name = 'Person B', Company__c = company.Id),
            new Referral__c(Name = 'Person C', Company__c = company.Id)
        };
        ReferralBoardController.maxCards = 2;

        ReferralBoardController.Board board = ReferralBoardController.getBoard();

        Assert.areEqual(2, board.cards.size());
        Assert.isTrue(board.truncated);
        Assert.areEqual(2, board.limitUsed);
    }

    @IsTest
    static void longNotesAreShortenedInThePreview() {
        Company__c company = makeCompany('Notes Co');
        insert new Referral__c(Name = 'Person A', Company__c = company.Id, Notes__c = 'x'.repeat(400));

        ReferralBoardController.Board board = ReferralBoardController.getBoard();

        Assert.areEqual(120, board.cards[0].notesPreview.length());
    }

    @IsTest
    static void movingACardChangesOnlyItsStatus() {
        Company__c company = makeCompany('Move Co');
        Referral__c referral = new Referral__c(
            Name = 'Person A',
            Company__c = company.Id,
            Status__c = 'Asked',
            Relationship__c = 'Friend'
        );
        insert referral;

        ReferralBoardController.Card card = ReferralBoardController.moveCard(referral.Id, 'Agreed');

        Assert.areEqual('Agreed', card.status);
        Referral__c saved = [
            SELECT Status__c, Relationship__c, Name
            FROM Referral__c
            WHERE Id = :referral.Id
        ];
        Assert.areEqual('Agreed', saved.Status__c);
        Assert.areEqual('Friend', saved.Relationship__c);
        Assert.areEqual('Person A', saved.Name);
    }

    @IsTest
    static void unknownOrBlankStatusIsRejected() {
        Company__c company = makeCompany('Reject Co');
        Referral__c referral = new Referral__c(
            Name = 'Person A',
            Company__c = company.Id,
            Status__c = 'Asked'
        );
        insert referral;

        for (String bad : new List<String>{ 'Nonsense', '', null }) {
            Boolean rejected = false;
            try {
                ReferralBoardController.moveCard(referral.Id, bad);
            } catch (AuraHandledException e) {
                rejected = true;
            }
            Assert.isTrue(rejected, 'Should reject status: ' + bad);
        }
        Assert.areEqual('Asked', [SELECT Status__c FROM Referral__c WHERE Id = :referral.Id].Status__c);
    }

    @IsTest
    static void missingReferralIsRejected() {
        Id missing = Id.valueOf(Referral__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        String message;
        try {
            ReferralBoardController.moveCard(missing, 'Agreed');
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }
        Assert.isNotNull(message);
        Assert.isTrue(message.contains('not found'), message);
    }
}
