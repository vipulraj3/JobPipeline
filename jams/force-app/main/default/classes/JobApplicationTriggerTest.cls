@IsTest
private class JobApplicationTriggerTest {
    @IsTest
    static void copiesCompanySetsKeyAndDefaultStatus() {
        Company__c company = new Company__c(Name = 'Acme Corp');
        insert company;
        Job_Opening__c opening = new Job_Opening__c(Name = 'Dev', Company__c = company.Id);
        insert opening;

        Job_Application__c application = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Channel__c = 'Email'
        );
        insert application;

        Job_Application__c saved = [
            SELECT Company__c, Status__c, Duplicate_Key__c
            FROM Job_Application__c
            WHERE Id = :application.Id
        ];
        Assert.areEqual(company.Id, saved.Company__c);
        Assert.areEqual('Draft Prepared', saved.Status__c);
        Assert.areEqual(String.valueOf(opening.Id) + '|email', saved.Duplicate_Key__c);
    }

    @IsTest
    static void doesNotOverwriteExplicitCompany() {
        Company__c fromOpening = new Company__c(Name = 'Opening Co');
        Company__c explicit = new Company__c(Name = 'Explicit Co');
        insert new List<Company__c>{ fromOpening, explicit };
        Job_Opening__c opening = new Job_Opening__c(Name = 'Dev', Company__c = fromOpening.Id);
        insert opening;

        Job_Application__c application = new Job_Application__c(
            Job_Opening__c = opening.Id,
            Company__c = explicit.Id,
            Channel__c = 'Portal'
        );
        insert application;

        Assert.areEqual(
            explicit.Id,
            [SELECT Company__c FROM Job_Application__c WHERE Id = :application.Id].Company__c
        );
    }

    @IsTest
    static void duplicateApplicationForSameOpeningAndChannelIsRejected() {
        Job_Opening__c opening = new Job_Opening__c(Name = 'Dev');
        insert opening;
        insert new Job_Application__c(Job_Opening__c = opening.Id, Channel__c = 'Email');

        Database.SaveResult duplicate = Database.insert(
            new Job_Application__c(Job_Opening__c = opening.Id, Channel__c = 'Email'),
            false
        );
        Assert.isFalse(duplicate.isSuccess(), 'Same opening and channel must be rejected');
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, duplicate.getErrors()[0].getStatusCode());

        Database.SaveResult otherChannel = Database.insert(
            new Job_Application__c(Job_Opening__c = opening.Id, Channel__c = 'Portal'),
            false
        );
        Assert.isTrue(otherChannel.isSuccess(), 'A different channel is a different application');
    }

    @IsTest
    static void applicationWithoutOpeningHasNoKey() {
        Job_Application__c application = new Job_Application__c(Channel__c = 'Email');
        insert application;
        Job_Application__c saved = [
            SELECT Duplicate_Key__c, Status__c
            FROM Job_Application__c
            WHERE Id = :application.Id
        ];
        Assert.isNull(saved.Duplicate_Key__c);
        Assert.areEqual('Draft Prepared', saved.Status__c);
    }

    @IsTest
    static void bulkInsertOf200UsesOneQuery() {
        Company__c company = new Company__c(Name = 'Bulk Co');
        insert company;
        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Integer i = 0; i < 200; i++) {
            openings.add(new Job_Opening__c(Name = 'Role ' + i, Company__c = company.Id));
        }
        insert openings;

        List<Job_Application__c> applications = new List<Job_Application__c>();
        for (Job_Opening__c opening : openings) {
            applications.add(new Job_Application__c(Job_Opening__c = opening.Id, Channel__c = 'Email'));
        }

        Test.startTest();
        insert applications;
        Integer queries = Limits.getQueries();
        Test.stopTest();

        Assert.isTrue(queries <= 1, 'Handler must not query per record, used ' + queries);
        Assert.areEqual(200, [SELECT COUNT() FROM Job_Application__c WHERE Company__c = :company.Id]);
    }
}
