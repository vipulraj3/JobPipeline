@IsTest
private class JobCsvImporterTest {
    private static final String HEADER = 'Company,Title,Location,Min Experience,Max Experience,URL,Skills,Description,Source\n';

    @IsTest
    static void parserHandlesQuotesCommasLineBreaksCrlfAndBom() {
        String csv =
            String.fromCharArray(new List<Integer>{ 65279 }) +
            'a,b\r\n"x, y","say ""hi"""\r\n\r\n"line1\nline2",z\r\n';
        List<List<String>> rows = JobCsvImporter.parseCsv(csv);

        Assert.areEqual(3, rows.size(), 'The blank line must be skipped.');
        Assert.areEqual('a', rows[0][0]);
        Assert.areEqual('x, y', rows[1][0]);
        Assert.areEqual('say "hi"', rows[1][1]);
        Assert.areEqual('line1\nline2', rows[2][0]);
        Assert.areEqual('z', rows[2][1]);
    }

    @IsTest
    static void locationsAndSourcesAreMappedToTheAllowedLists() {
        Assert.areEqual('Bengaluru', JobCsvImporter.mapLocation('Bangalore, Karnataka'));
        Assert.areEqual('Gurugram', JobCsvImporter.mapLocation('Gurgaon'));
        Assert.areEqual('Remote', JobCsvImporter.mapLocation('Remote - India'));
        Assert.areEqual('Pune', JobCsvImporter.mapLocation('Hinjewadi, Pune'));
        Assert.areEqual('Other', JobCsvImporter.mapLocation('Berlin'));
        Assert.isNull(JobCsvImporter.mapLocation(null));
        Assert.areEqual('LinkedIn', JobCsvImporter.mapSource('linkedin'));
        Assert.areEqual('Other', JobCsvImporter.mapSource('Monster'));
        Assert.areEqual('Other', JobCsvImporter.mapSource(null));
    }

    @IsTest
    static void goodRowsArePreviewedAsReady() {
        String csv =
            HEADER +
            'Infosys,Salesforce Developer,Pune,0,2,https://example.com/job/1,"Apex, LWC",Great role,Naukri\n' +
            'Wipro,Salesforce Admin,Remote,,,,,,\n';
        JobCsvImporter.Preview p = JobCsvImporter.preview(csv);

        Assert.isTrue(p.problems.isEmpty(), String.valueOf(p.problems));
        Assert.areEqual(2, p.rows.size());
        Assert.areEqual(2, p.readyCount);
        Assert.areEqual('Pune', p.rows[0].location);
        Assert.areEqual(0, p.rows[0].experienceMin);
        Assert.areEqual(2, p.rows[0].experienceMax);
        Assert.areEqual('Naukri', p.rows[0].source);
        Assert.areEqual('Apex, LWC', p.rows[0].skills);
        Assert.areEqual('Remote', p.rows[1].location);
        Assert.areEqual('Other', p.rows[1].source);
    }

    @IsTest
    static void headerAliasesAndOrderDoNotMatter() {
        String csv = 'job title,COMPANY NAME,Notes\nSalesforce Developer,Infosys,A note\n';
        JobCsvImporter.Preview p = JobCsvImporter.preview(csv);

        Assert.areEqual(1, p.readyCount, String.valueOf(p.problems));
        Assert.areEqual('Infosys', p.rows[0].company);
        Assert.areEqual('A note', p.rows[0].description);
    }

    @IsTest
    static void fileLevelProblemsStopEverything() {
        Assert.isFalse(JobCsvImporter.preview(null).problems.isEmpty());
        Assert.isFalse(JobCsvImporter.preview('   ').problems.isEmpty());
        Assert.isFalse(
            JobCsvImporter.preview('Name,Place\nA,B\n').problems.isEmpty(),
            'Missing Company/Title columns.'
        );
        Assert.isFalse(
            JobCsvImporter.preview(HEADER + 'x'.repeat(JobCsvImporter.MAX_CHARS)).problems.isEmpty(),
            'Too large.'
        );

        String many = HEADER;
        for (Integer i = 0; i <= JobCsvImporter.MAX_ROWS; i++) {
            many += 'Co' + i + ',Role ' + i + ',Pune,,,,,,\n';
        }
        Assert.isFalse(JobCsvImporter.preview(many).problems.isEmpty(), 'Too many rows.');
        JobCsvImporter.ImportResult res = JobCsvImporter.importCsv('Name,Place\nA,B\n');
        Assert.areEqual(0, res.created);
        Assert.isNotNull(res.message);
    }

    @IsTest
    static void badRowsAreFlaggedWithPlainReasons() {
        String csv =
            HEADER +
            ',No company,Pune,,,,,,\n' +
            'Acme,,Pune,,,,,,\n' +
            'Acme,Bad url,Pune,,,not a url,,,\n' +
            'Acme,Backwards,Pune,5,2,,,,\n' +
            'Acme,Not a number,Pune,abc,,,,,\n' +
            'Acme,' +
            'T'.repeat(81) +
            ',Pune,,,,,,\n';
        JobCsvImporter.Preview p = JobCsvImporter.preview(csv);

        Assert.areEqual(6, p.rows.size());
        Assert.areEqual(6, p.invalidCount);
        Assert.areEqual(0, p.readyCount);
        for (JobCsvImporter.Row r : p.rows) {
            Assert.isFalse(r.problems.isEmpty(), 'Row ' + r.rowNumber + ' should have a problem.');
            Assert.isFalse(r.ready);
        }
    }

    @IsTest
    static void duplicatesAgainstTheOrgAndInsideTheFileAreFlagged() {
        Company__c company = new Company__c(Name = 'Acme');
        insert company;
        insert new Job_Opening__c(
            Name = 'Salesforce Developer',
            Company__c = company.Id,
            Location__c = 'Pune'
        );

        String csv =
            HEADER +
            'Acme,Salesforce Developer,Pune,,,,,,\n' +
            'Beta,Salesforce Developer,Pune,,,,,,\n' +
            'Beta,Salesforce Developer,Pune,,,,,,\n';
        JobCsvImporter.Preview p = JobCsvImporter.preview(csv);

        Assert.isTrue(p.rows[0].duplicate, 'Already in the org.');
        Assert.isTrue(p.rows[1].ready);
        Assert.isTrue(p.rows[2].duplicate, 'Repeated inside the file.');
        Assert.areEqual(1, p.readyCount);
        Assert.areEqual(2, p.duplicateCount);
    }

    @IsTest
    static void importCreatesOpeningsAndCompaniesAndReusesExistingCompanies() {
        Company__c existing = new Company__c(Name = 'Infosys');
        insert existing;
        String csv =
            HEADER +
            'INFOSYS,Salesforce Developer,Pune,0,2,https://example.com/1,"Apex, LWC",Good,LinkedIn\n' +
            'Wipro,Salesforce Admin,Remote,,,,,,\n';

        Test.startTest();
        JobCsvImporter.ImportResult res = JobCsvImporter.importCsv(csv);
        Test.stopTest();

        Assert.areEqual(2, res.created, res.message);
        Assert.areEqual(1, res.companiesCreated, 'Only Wipro is new; INFOSYS matches Infosys.');
        Assert.areEqual(2, [SELECT COUNT() FROM Company__c]);
        Job_Opening__c opening = [
            SELECT
                Name,
                Company__c,
                Location__c,
                Experience_Min__c,
                Experience_Max__c,
                Job_URL__c,
                Skills_Required__c,
                Source__c,
                Status__c,
                Date_Discovered__c
            FROM Job_Opening__c
            WHERE Name = 'Salesforce Developer'
        ];
        Assert.areEqual(existing.Id, opening.Company__c);
        Assert.areEqual('Pune', opening.Location__c);
        Assert.areEqual(0, opening.Experience_Min__c);
        Assert.areEqual(2, opening.Experience_Max__c);
        Assert.areEqual('https://example.com/1', opening.Job_URL__c);
        Assert.areEqual('Apex, LWC', opening.Skills_Required__c);
        Assert.areEqual('LinkedIn', opening.Source__c);
        Assert.areEqual('Verification Pending', opening.Status__c);
        Assert.isNotNull(opening.Date_Discovered__c);
    }

    @IsTest
    static void importSkipsBadAndDuplicateRowsAndNeverImportsThemTwice() {
        String csv =
            HEADER +
            'Acme,Salesforce Developer,Pune,,,,,,\n' +
            'Acme,,Pune,,,,,,\n' +
            'Acme,Salesforce Developer,Pune,,,,,,\n';

        Test.startTest();
        JobCsvImporter.ImportResult first = JobCsvImporter.importCsv(csv);
        JobCsvImporter.ImportResult second = JobCsvImporter.importCsv(csv);
        Test.stopTest();

        Assert.areEqual(1, first.created);
        Assert.areEqual(1, first.skippedInvalid);
        Assert.areEqual(1, first.skippedDuplicates);
        Assert.areEqual(0, second.created, 'Running the same import again must create nothing.');
        Assert.areEqual(1, [SELECT COUNT() FROM Job_Opening__c]);
    }

    @IsTest
    static void unrecognisedLocationKeepsTheOriginalTextInTheDescription() {
        String csv = HEADER + 'Acme,Salesforce Developer,Berlin,,,,,Nice team,\n';

        JobCsvImporter.ImportResult res = JobCsvImporter.importCsv(csv);

        Assert.areEqual(1, res.created, res.message);
        Job_Opening__c opening = [SELECT Location__c, Job_Description__c FROM Job_Opening__c LIMIT 1];
        Assert.areEqual('Other', opening.Location__c);
        Assert.isTrue(
            opening.Job_Description__c.startsWith('Location (as listed): Berlin'),
            opening.Job_Description__c
        );
        Assert.isTrue(opening.Job_Description__c.contains('Nice team'));
    }

    @IsTest
    static void nothingReadyImportsNothing() {
        JobCsvImporter.ImportResult res = JobCsvImporter.importCsv(HEADER + 'Acme,,Pune,,,,,,\n');

        Assert.areEqual(0, res.created);
        Assert.areEqual(1, res.skippedInvalid);
        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Company__c],
            'No company may be created when nothing is ready.'
        );
    }
}
