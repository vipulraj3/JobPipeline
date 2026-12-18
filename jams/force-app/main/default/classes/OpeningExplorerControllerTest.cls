@IsTest
private class OpeningExplorerControllerTest {
    @TestSetup
    static void makeData() {
        Company__c alpha = new Company__c(Name = 'Alpha Corp');
        Company__c beta = new Company__c(Name = 'Beta Ltd');
        insert new List<Company__c>{ alpha, beta };

        insert new List<Job_Opening__c>{
            new Job_Opening__c(Name = 'Apex Developer', Company__c = alpha.Id, Location__c = 'Pune'),
            new Job_Opening__c(
                Name = 'LWC Developer',
                Company__c = beta.Id,
                Location__c = 'Hyderabad',
                Status__c = 'Shortlisted'
            ),
            new Job_Opening__c(Name = 'Salesforce Admin', Company__c = alpha.Id, Location__c = 'Noida')
        };
    }

    @IsTest
    static void returnsEveryStatusAndAllRowsWithoutFilters() {
        OpeningExplorerController.Result result = OpeningExplorerController.getOpenings(null, null);

        Integer expected = Job_Opening__c.Status__c.getDescribe().getPicklistValues().size();
        Assert.areEqual(expected, result.statuses.size());
        Assert.areEqual(3, result.rows.size());
        Assert.isFalse(result.truncated);
    }

    @IsTest
    static void filtersByStatusAndSearch() {
        Assert.areEqual(2, OpeningExplorerController.getOpenings('Verification Pending', null).rows.size());
        Assert.areEqual(1, OpeningExplorerController.getOpenings('Shortlisted', '').rows.size());
        // company name, case-insensitive
        Assert.areEqual(1, OpeningExplorerController.getOpenings(null, 'beta').rows.size());
        // location
        Assert.areEqual(1, OpeningExplorerController.getOpenings(null, 'pune').rows.size());
        // role name, combined with a status
        Assert.areEqual(
            1,
            OpeningExplorerController.getOpenings('Verification Pending', 'admin').rows.size()
        );
        Assert.areEqual(0, OpeningExplorerController.getOpenings('Shortlisted', 'alpha').rows.size());
    }

    @IsTest
    static void returnsCompanyAndLocationOnTheRow() {
        OpeningExplorerController.Row row = OpeningExplorerController.getOpenings(null, 'LWC').rows[0];
        Assert.areEqual('LWC Developer', row.name);
        Assert.areEqual('Beta Ltd', row.company);
        Assert.areEqual('Hyderabad', row.location);
        Assert.areEqual('Shortlisted', row.status);
    }

    @IsTest
    static void percentSignInSearchIsLiteralNotAWildcard() {
        Assert.areEqual(0, OpeningExplorerController.getOpenings(null, '%').rows.size());
        Assert.areEqual(0, OpeningExplorerController.getOpenings(null, '_').rows.size());
    }

    @IsTest
    static void truncatesAtTheLimit() {
        OpeningExplorerController.maxRows = 2;
        OpeningExplorerController.Result result = OpeningExplorerController.getOpenings(null, null);
        Assert.areEqual(2, result.rows.size());
        Assert.isTrue(result.truncated);
        Assert.areEqual(2, result.limitUsed);
    }

    @IsTest
    static void setStatusUpdatesSelectedOpenings() {
        List<Job_Opening__c> pending = [
            SELECT Id
            FROM Job_Opening__c
            WHERE Status__c = 'Verification Pending'
        ];
        List<Id> ids = new List<Id>();
        for (Job_Opening__c opening : pending) {
            ids.add(opening.Id);
        }

        OpeningExplorerController.UpdateResult outcome = OpeningExplorerController.setStatus(ids, 'Skipped');

        Assert.areEqual(2, outcome.updated);
        Assert.areEqual(0, outcome.failed);
        Assert.areEqual(2, [SELECT COUNT() FROM Job_Opening__c WHERE Status__c = 'Skipped']);
    }

    @IsTest
    static void unreachableIdCountsAsFailed() {
        Job_Opening__c real = [SELECT Id FROM Job_Opening__c LIMIT 1];
        Id missing = Id.valueOf(Job_Opening__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');

        OpeningExplorerController.UpdateResult outcome = OpeningExplorerController.setStatus(
            new List<Id>{ real.Id, missing },
            'Open'
        );

        Assert.areEqual(1, outcome.updated);
        Assert.areEqual(1, outcome.failed);
    }

    @IsTest
    static void setStatusRejectsBadInput() {
        Job_Opening__c real = [SELECT Id FROM Job_Opening__c LIMIT 1];
        List<Id> noIds = new List<Id>();
        List<Id> oneId = new List<Id>{ real.Id };

        assertRejected(noIds, 'Open', 'at least one');
        assertRejected(null, 'Open', 'at least one');
        assertRejected(oneId, 'Nonsense', 'Unknown status');
        assertRejected(oneId, '', 'Unknown status');
    }

    private static void assertRejected(List<Id> ids, String status, String expectedText) {
        String message;
        try {
            OpeningExplorerController.setStatus(ids, status);
        } catch (AuraHandledException e) {
            message = e.getMessage();
        }
        Assert.isNotNull(message, 'Expected a rejection for status: ' + status);
        Assert.isTrue(message.contains(expectedText), message);
    }
}
