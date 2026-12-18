@IsTest
private class DashboardInsightsControllerTest {
    @IsTest
    static void emptyOrgGivesEmptyInsights() {
        DashboardInsightsController.Insights r = DashboardInsightsController.getInsights();
        Assert.areEqual(0, r.topMatches.size());
        Assert.areEqual(0, r.sources.size());
        Assert.areEqual(0, r.newOpenings7Days);
        Assert.areEqual(0, r.interviews.size());
    }

    @IsTest
    static void topMatchesAreSortedAndOnlyReviewableOpeningsCount() {
        Company__c company = new Company__c(Name = 'Insight Co');
        insert company;
        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Integer i = 0; i < 8; i++) {
            openings.add(
                new Job_Opening__c(
                    Name = 'Insight Role ' + i,
                    Company__c = company.Id,
                    Location__c = 'Pune',
                    Source__c = Math.mod(i, 2) == 0 ? 'Jooble' : 'JSearch',
                    Match_Score__c = 40 + i * 5,
                    Job_URL__c = 'https://example.com/' + i
                )
            );
        }
        openings.add(
            new Job_Opening__c(
                Name = 'Applied Role',
                Company__c = company.Id,
                Location__c = 'Pune',
                Source__c = 'Adzuna',
                Match_Score__c = 99,
                Status__c = 'Applied'
            )
        );
        insert openings;

        DashboardInsightsController.Insights r = DashboardInsightsController.getInsights();

        Assert.areEqual(DashboardInsightsController.TOP_MATCHES, r.topMatches.size());
        Assert.areEqual(
            'Insight Role 7',
            r.topMatches[0].title,
            'Highest score first; applied ones are left out.'
        );
        Assert.areEqual(75, r.topMatches[0].score);
        Assert.areEqual('Insight Co', r.topMatches[0].company);
        Assert.areEqual(9, r.newOpenings7Days);
        Assert.areEqual(9, r.openingsTotal);
        Assert.areEqual(2, r.strongMatches, 'Scores 70 and 75 are strong matches.');
        Integer counted = 0;
        for (DashboardInsightsController.SourceCount s : r.sources) {
            counted += s.total;
        }
        Assert.areEqual(9, counted);
        Assert.areEqual(3, r.sources.size());
    }
}
