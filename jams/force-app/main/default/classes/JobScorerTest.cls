@IsTest
private class JobScorerTest {

    private static Job_Opening__c opening(String title, String location) {
        return new Job_Opening__c(Name = title, Location__c = location);
    }

    private static Integer score(Job_Opening__c o, String company, Set<String> preferred) {
        return JobScorer.evaluate(o, company, preferred).score;
    }

    private static Set<String> infosys() {
        return new Set<String>{ 'infosys' };
    }

    @IsTest
    static void bestCaseAddsEverythingUpToNinetyFive() {
        Job_Opening__c o = opening('Salesforce Developer', 'Pune');
        o.Experience_Min__c = 0;
        o.Experience_Max__c = 2;
        Assert.areEqual(95, score(o, 'Infosys Limited', infosys()), 'company 30 + skills 30 + experience 20 + Pune 15');
    }

    @IsTest
    static void citiesScoreInYourPriorityOrder() {
        Integer pune = score(opening('Salesforce Developer', 'Pune'), 'Acme', infosys());
        Integer hyd = score(opening('Salesforce Developer', 'Hyderabad'), 'Acme', infosys());
        Integer blr = score(opening('Salesforce Developer', 'Bengaluru'), 'Acme', infosys());
        Integer noida = score(opening('Salesforce Developer', 'Noida'), 'Acme', infosys());
        Integer gurugram = score(opening('Salesforce Developer', 'Gurugram'), 'Acme', infosys());
        Assert.isTrue(pune > hyd && hyd > blr && blr > noida && noida > gurugram,
            'Order was ' + pune + ' ' + hyd + ' ' + blr + ' ' + noida + ' ' + gurugram);
    }

    @IsTest
    static void remoteOpenToIndiaScoresAndRemoteRestrictedElsewhereIsZero() {
        Job_Opening__c worldwide = opening('Salesforce Developer', 'Remote');
        worldwide.Job_Description__c = 'Source: Remotive\nWho can apply: Worldwide\nType: full_time';
        Assert.areEqual(45, score(worldwide, 'Acme', infosys()), 'skills 30 + experience unknown 10 + remote 5');

        Job_Opening__c usOnly = opening('Salesforce Developer', 'Remote');
        usOnly.Job_Description__c = 'Source: Remotive\nWho can apply: USA only\nType: full_time';
        JobScorer.Result r = JobScorer.evaluate(usOnly, 'Infosys', infosys());
        Assert.areEqual(0, r.score);
        Assert.isTrue(r.reasons[0].contains('USA only'), r.reasons[0]);

        Job_Opening__c unstated = opening('Salesforce Developer', 'Remote');
        Assert.areEqual(45, score(unstated, 'Acme', infosys()), 'A remote job with no stated region is not zeroed.');
    }

    @IsTest
    static void onsiteOutsideIndiaIsZeroButIndianCitiesNotInTheListAreFine() {
        Job_Opening__c berlin = opening('Salesforce Developer', 'Other');
        berlin.Job_Description__c = 'Location (as listed): Berlin\n\nNice team';
        Assert.areEqual(0, score(berlin, 'Infosys', infosys()));

        Job_Opening__c chennai = opening('Salesforce Developer', 'Other');
        chennai.Job_Description__c = 'Location (as listed): Chennai, Tamil Nadu';
        chennai.Experience_Min__c = 1;
        Assert.areEqual(50, score(chennai, 'Acme', infosys()), 'skills 30 + experience 20 + no city points');

        Job_Opening__c unknownOther = opening('Salesforce Developer', 'Other');
        Assert.areEqual(40, score(unknownOther, 'Acme', infosys()), 'skills 30 + experience unknown 10');
    }

    @IsTest
    static void noLocationMeansNoScore() {
        JobScorer.Result r = JobScorer.evaluate(opening('Salesforce Developer', null), 'Infosys', infosys());
        Assert.isNull(r.score);
        Assert.isFalse(r.reasons.isEmpty());
    }

    @IsTest
    static void salesforceInDescriptionOnlyEarnsHalf() {
        Job_Opening__c o = opening('Developer', 'Pune');
        o.Job_Description__c = 'We use Salesforce heavily.';
        Assert.areEqual(40, score(o, 'Acme', infosys()), 'description 15 + experience unknown 10 + Pune 15');
        Assert.areEqual(25, score(opening('Developer', 'Pune'), 'Acme', infosys()), 'no skills: 10 + 15');
    }

    @IsTest
    static void seniorTitlesAndHighExperienceDoNotEarnTheFresherPoints() {
        Assert.areEqual(42, score(opening('Senior Salesforce Architect', 'Hyderabad'), 'Acme', infosys()),
            'skills 30 + Hyderabad 12, no experience points');
        Job_Opening__c experienced = opening('Salesforce Developer', 'Hyderabad');
        experienced.Experience_Min__c = 5;
        Assert.areEqual(42, score(experienced, 'Acme', infosys()));
        Job_Opening__c onlyMax = opening('Salesforce Developer', 'Hyderabad');
        onlyMax.Experience_Max__c = 2;
        Assert.areEqual(62, score(onlyMax, 'Acme', infosys()), 'max 2 counts as a fit');
    }

    @IsTest
    static void companyMatchingIgnoresCaseSuffixesAndSubsidiaryNames() {
        Set<String> preferred = new Set<String>{ 'tata consultancy services', 'cognizant', 'ibm' };
        Job_Opening__c o = opening('Salesforce Developer', 'Pune');
        o.Experience_Min__c = 0;
        Assert.areEqual(95, score(o, 'TATA CONSULTANCY SERVICES Pvt. Ltd.', preferred));
        Assert.areEqual(95, score(o, 'Cognizant Technology Solutions', preferred));
        Assert.areEqual(65, score(o, 'Ibmx', preferred), 'ibmx is not ibm');
        Assert.areEqual(65, score(o, null, preferred));
        Assert.areEqual(65, score(o, 'Acme', null));
    }

    @IsTest
    static void normalizeCompanyDropsPunctuationAndNoiseWords() {
        Assert.areEqual('infosys', JobScorer.normalizeCompany('  Infosys Ltd. '));
        Assert.areEqual('', JobScorer.normalizeCompany(null));
        Assert.areEqual('', JobScorer.normalizeCompany('Pvt Ltd'));
    }

    @IsTest
    static void preferredCompaniesReadTheSettingOrFallBackToTheBuiltInList() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Preferred_Companies__c = 'Acme Corp, Zeta;\nBeta Inc');
        Assert.areEqual(new Set<String>{ 'acme corp', 'zeta', 'beta inc' }, JobScorer.currentPreferred());

        JamsSettings.testOverride = new JAMS_Setting__mdt(Preferred_Companies__c = '   ');
        Assert.isTrue(JobScorer.currentPreferred().contains('infosys'), 'Blank uses the built-in list.');

        JamsSettings.testOverride = null;
        JamsSettings.simulateMissingRecord = true;
        Assert.isTrue(JobScorer.currentPreferred().contains('accenture'), 'Missing record uses the built-in list.');
    }

    @IsTest
    static void savingAnOpeningFillsTheScoreOnlyWhenItIsBlank() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Preferred_Companies__c = 'Infosys');
        Company__c company = new Company__c(Name = 'Infosys Limited');
        insert company;
        Job_Opening__c auto = new Job_Opening__c(
            Name = 'Salesforce Developer', Company__c = company.Id, Location__c = 'Pune', Experience_Min__c = 0
        );
        Job_Opening__c manual = new Job_Opening__c(
            Name = 'Salesforce Admin', Company__c = company.Id, Location__c = 'Pune', Match_Score__c = 7
        );
        insert new List<Job_Opening__c>{ auto, manual };

        Assert.areEqual(95, [SELECT Match_Score__c FROM Job_Opening__c WHERE Id = :auto.Id].Match_Score__c);
        Assert.areEqual(7, [SELECT Match_Score__c FROM Job_Opening__c WHERE Id = :manual.Id].Match_Score__c,
            'A score you typed yourself is never overwritten.');
    }
}
