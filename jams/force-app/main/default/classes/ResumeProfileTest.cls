@IsTest
private class ResumeProfileTest {
    private static Job_Opening__c opening(String title, String location, String description) {
        return new Job_Opening__c(Name = title, Location__c = location, Job_Description__c = description);
    }

    @IsTest
    static void resumeSkillsAddThreeEachUpToFifteen() {
        ResumeProfile.Fit two = ResumeProfile.evaluate('We need SOQL and Flow Builder skills.');
        // Labels come back sorted. Apex does not guarantee Map.keySet() order, so asserting the
        // old incidental order was asserting undefined behaviour; ResumeProfile now sorts.
        Assert.areEqual(new List<String>{ 'Flows', 'SOQL/SOSL' }, two.have);
        Assert.areEqual(6, two.points);

        ResumeProfile.Fit many = ResumeProfile.evaluate(
            'Triggers, SOQL, batch apex, flows, validation rules, permission sets, dashboards, JSON, Git, Data Loader'
        );
        Assert.isTrue(many.have.size() > 5, String.valueOf(many.have));
        Assert.areEqual(15, many.points, 'Capped at +15.');
        Assert.isTrue(many.reasons[0].startsWith('Matches your resume: '), many.reasons[0]);
    }

    @IsTest
    static void wholeWordsOnly() {
        Assert.isTrue(ResumeProfile.evaluate('JavaScript developer').have.contains('JavaScript'));
        Assert.isFalse(
            ResumeProfile.evaluate('JavaScript developer').have.contains('Java'),
            'Java is not JavaScript.'
        );
        Assert.isTrue(ResumeProfile.evaluate('Workflow rules').have.isEmpty(), 'Workflow is not Flows.');
        Assert.isTrue(
            ResumeProfile.evaluate('Apex and LWC only').have.isEmpty(),
            'The Match Score already counts these.'
        );
    }

    @IsTest
    static void fresherWordingAddsTenAndGapsTakeOffUpToTen() {
        Assert.isTrue(ResumeProfile.evaluate('Freshers can apply').fresherFriendly);
        Assert.isTrue(ResumeProfile.evaluate('Experience: 0 to 2 yrs').fresherFriendly);
        Assert.isTrue(ResumeProfile.evaluate('Entry-level role').fresherFriendly);
        Assert.isFalse(ResumeProfile.evaluate('10-12 years').fresherFriendly);
        Assert.areEqual(10, ResumeProfile.evaluate('Trainee developer').points);

        ResumeProfile.Fit gaps = ResumeProfile.evaluate('CPQ, Vlocity, Marketing Cloud and MuleSoft');
        Assert.areEqual(4, gaps.gaps.size());
        Assert.areEqual(-10, gaps.points, 'Capped at -10.');
    }

    @IsTest
    static void emptyTextGivesNothing() {
        ResumeProfile.Fit f = ResumeProfile.evaluate(null);
        Assert.areEqual(0, f.points);
        Assert.isTrue(f.reasons.isEmpty());
    }

    @IsTest
    static void theMatchScoreUsesTheResumeFit() {
        Set<String> none = new Set<String>();
        // skills 30 + Pune 15 + experience unknown 10 = 55; + SOQL, Triggers 6 + fresher 10 = 71
        JobScorer.Result r = JobScorer.evaluate(
            opening('Salesforce Developer', 'Pune', 'Freshers welcome. SOQL and triggers.'),
            'Acme',
            none
        );
        Assert.areEqual(71, r.score, String.valueOf(r.reasons));
        Assert.isTrue(String.join(r.reasons, '|').contains('Open to freshers (+10)'));

        // skills 30 + Pune 15 + experience unknown 10 = 55; - CPQ 5 = 50
        Assert.areEqual(
            50,
            JobScorer.evaluate(
                    opening('Salesforce Developer', 'Pune', 'Strong CPQ background.'),
                    'Acme',
                    none
                )
                .score
        );

        // A score never drops below 0.
        Assert.areEqual(
            0,
            JobScorer.evaluate(opening('Consultant', 'Other', 'CPQ, MuleSoft, Vlocity.'), 'Acme', none).score
        );
    }

    @IsTest
    static void nonSalesforceTechTakesOffTenEachUpToThirty() {
        ResumeProfile.Fit aws = ResumeProfile.evaluate('Salesforce developer with AWS Lambda experience');
        Assert.areEqual(new List<String>{ 'AWS' }, aws.offStack);
        Assert.areEqual(-10, aws.points);

        ResumeProfile.Fit many = ResumeProfile.evaluate(
            'AWS, Python, React, Docker and C# required. Also .NET.'
        );
        Assert.isTrue(many.offStack.contains('.NET/C#'), String.valueOf(many.offStack));
        Assert.areEqual(-30, many.points, 'Capped at -30.');
        Assert.isTrue(String.join(many.reasons, '|').contains('Asks for non-Salesforce tech'));

        Assert.isTrue(
            ResumeProfile.evaluate('Salesforce LWC and JavaScript').offStack.isEmpty(),
            'JavaScript is fine.'
        );
        Assert.isTrue(
            ResumeProfile.evaluate('Reactive teams, sapling, laws').offStack.isEmpty(),
            'Whole words only.'
        );
        Assert.isFalse(
            ResumeProfile.evaluate('Java and SQL').have.contains('Java'),
            'Java is not on the profile.'
        );

        Set<String> none = new Set<String>();
        // skills 30 + Pune 15 + experience unknown 10 = 55; + fresher 10 = 65; - AWS 10 = 55
        Assert.areEqual(
            55,
            JobScorer.evaluate(
                    opening('Salesforce Developer', 'Pune', 'Freshers welcome. AWS experience.'),
                    'Acme',
                    none
                )
                .score
        );
    }
}
