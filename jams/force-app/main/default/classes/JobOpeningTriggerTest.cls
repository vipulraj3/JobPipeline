@IsTest
private class JobOpeningTriggerTest {
    @IsTest
    static void setsKeyStatusAndDiscoveryDate() {
        Company__c company = new Company__c(Name = 'Acme Corp');
        insert company;

        Job_Opening__c opening = new Job_Opening__c(
            Name = '  Salesforce   Developer ',
            Company__c = company.Id,
            Location__c = 'Pune'
        );
        insert opening;

        Job_Opening__c saved = [
            SELECT Duplicate_Key__c, Status__c, Date_Discovered__c
            FROM Job_Opening__c
            WHERE Id = :opening.Id
        ];
        Assert.areEqual('acme corp|salesforce developer|pune', saved.Duplicate_Key__c);
        Assert.areEqual('Verification Pending', saved.Status__c);
        Assert.areEqual(Date.today(), saved.Date_Discovered__c);
    }

    @IsTest
    static void keepsExplicitStatus() {
        Job_Opening__c opening = new Job_Opening__c(Name = 'Admin', Status__c = 'Open');
        insert opening;
        Assert.areEqual('Open', [SELECT Status__c FROM Job_Opening__c WHERE Id = :opening.Id].Status__c);
    }

    @IsTest
    static void keyFollowsLocationChange() {
        Job_Opening__c opening = new Job_Opening__c(Name = 'Dev', Location__c = 'Pune');
        insert opening;
        opening.Location__c = 'Noida';
        update opening;
        Assert.areEqual(
            '|dev|noida',
            [SELECT Duplicate_Key__c FROM Job_Opening__c WHERE Id = :opening.Id].Duplicate_Key__c
        );
    }

    @IsTest
    static void duplicateOpeningIsRejectedIgnoringCase() {
        Company__c company = new Company__c(Name = 'Acme Corp');
        insert company;
        insert new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = company.Id,
            Location__c = 'Pune'
        );

        Database.SaveResult result = Database.insert(
            new Job_Opening__c(Name = 'SALESFORCE DEVELOPER', Company__c = company.Id, Location__c = 'Pune'),
            false
        );
        Assert.isFalse(result.isSuccess(), 'Duplicate opening must be rejected');
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, result.getErrors()[0].getStatusCode());
    }

    @IsTest
    static void bulkInsertOf200UsesOneQuery() {
        Company__c company = new Company__c(Name = 'Bulk Co');
        insert company;
        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Integer i = 0; i < 200; i++) {
            openings.add(
                new Job_Opening__c(Name = 'Role ' + i, Company__c = company.Id, Location__c = 'Pune')
            );
        }

        Test.startTest();
        insert openings;
        Integer queries = Limits.getQueries();
        Test.stopTest();

        Assert.isTrue(queries <= 1, 'Handler must not query per record, used ' + queries);
        Assert.areEqual(200, [SELECT COUNT() FROM Job_Opening__c WHERE Duplicate_Key__c LIKE 'bulk co|%']);
    }
}
