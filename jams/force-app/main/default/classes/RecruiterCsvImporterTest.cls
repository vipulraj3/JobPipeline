@IsTest
private class RecruiterCsvImporterTest {
    @IsTest
    static void importsValidRowsAndMatchesExistingCompanies() {
        insert new Company__c(Name = 'Infosys Limited');
        String csv =
            'Hiring Manager Name,Work Email,Company\r\n' +
            'Neha Sharma,Neha@Infosys.example.com,Infosys\r\n' +
            '"Rao, Arjun",arjun@tcs.example.com,"Tata Consultancy Services"\r\n' +
            'No Email,,Acme\r\n' +
            'Bad Email,not-an-email,Acme\r\n' +
            'Missing Company,x@y.example.com,\r\n' +
            'Neha Again,neha@infosys.example.com,Infosys\r\n' +
            ',,\r\n';

        RecruiterCsvImporter.Result r = RecruiterCsvImporter.importCsv(csv);

        Assert.areEqual(2, r.created, r.message);
        Assert.areEqual(1, r.duplicates);
        Assert.areEqual(3, r.invalid);
        Assert.areEqual(1, r.companiesCreated, 'Infosys matched the existing Infosys Limited.');
        Assert.areEqual(3, r.problems.size());
        Recruiter__c neha = [
            SELECT Email__c, Email_Verified__c, Email_Source__c, Company__r.Name
            FROM Recruiter__c
            WHERE Name = 'Neha Sharma'
        ];
        Assert.areEqual('neha@infosys.example.com', neha.Email__c);
        // An import must NOT grant verification. Email_Verified__c is the only gate between
        // outreach and a real person's inbox, and a format regex is not verification.
        Assert.isFalse(neha.Email_Verified__c, 'Imported managers start unverified.');
        Assert.isTrue(r.message.contains('not verified yet'), r.message);
        Assert.areEqual('Other', neha.Email_Source__c);
        Assert.areEqual('Infosys Limited', neha.Company__r.Name);
        Assert.areEqual(1, [SELECT COUNT() FROM Recruiter__c WHERE Name = 'Rao, Arjun']);
    }

    @IsTest
    static void knownAddressesAreSkipped() {
        RecruiterCsvImporter.importCsv('name,email,company\nNeha,neha@infosys.example.com,Infosys');
        RecruiterCsvImporter.Result again = RecruiterCsvImporter.importCsv(
            'name,email,company\nNeha,NEHA@infosys.example.com,Infosys'
        );
        Assert.areEqual(0, again.created);
        Assert.areEqual(1, again.duplicates);
        Assert.areEqual(1, [SELECT COUNT() FROM Recruiter__c]);
    }

    @IsTest
    static void aWrongHeaderOrEmptyFileIsExplained() {
        Assert.isTrue(RecruiterCsvImporter.importCsv('').message.contains('empty'));
        Assert.isTrue(RecruiterCsvImporter.importCsv('first,second\na,b').message.contains('header'));
        String big = 'name,email,company\n';
        for (Integer i = 0; i <= RecruiterCsvImporter.MAX_ROWS; i++) {
            big += 'N' + i + ',n' + i + '@x.example.com,C\n';
        }
        Assert.isTrue(RecruiterCsvImporter.importCsv(big).message.contains('more than'));
    }

    @IsTest
    static void parserHandlesQuotesAndLineEnds() {
        List<List<String>> rows = RecruiterCsvImporter.parse('a,"b ""c"", d",e\r\nf,g,h');
        Assert.areEqual(2, rows.size());
        Assert.areEqual('b "c", d', rows[0][1]);
        Assert.areEqual('h', rows[1][2]);
    }
}
