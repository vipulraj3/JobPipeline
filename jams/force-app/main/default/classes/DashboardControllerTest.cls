@IsTest
private class DashboardControllerTest {
    @IsTest
    static void emptyOrgReturnsZerosAndEveryStatusRow() {
        DashboardController.Summary summary = DashboardController.getSummary();
        Assert.areEqual(0, summary.pendingVerification);
        Assert.areEqual(0, summary.activeApplications);
        Assert.areEqual(0, summary.followUpsDue);
        Assert.areEqual(DashboardController.PIPELINE.size(), summary.statusCounts.size());
        for (DashboardController.StatusCount row : summary.statusCounts) {
            Assert.areEqual(0, row.total, row.status + ' should be 0');
        }
    }

    @IsTest
    static void countsOpeningsAndApplications() {
        Date today = Date.today();

        List<Job_Opening__c> openings = new List<Job_Opening__c>{
            new Job_Opening__c(Name = 'Role 1'),
            new Job_Opening__c(Name = 'Role 2'),
            new Job_Opening__c(Name = 'Role 3'),
            new Job_Opening__c(Name = 'Role 4', Status__c = 'Shortlisted')
        };
        insert openings;

        insert new List<Job_Application__c>{
            // due today
            new Job_Application__c(
                Status__c = 'Applied',
                Applied_Date__c = today.addDays(-6),
                Next_Follow_Up_Date__c = today
            ),
            // overdue
            new Job_Application__c(
                Status__c = 'Follow-up Due',
                Applied_Date__c = today.addDays(-10),
                Next_Follow_Up_Date__c = today.addDays(-1)
            ),
            // due this week
            new Job_Application__c(
                Status__c = 'Applied',
                Applied_Date__c = today.addDays(-1),
                Next_Follow_Up_Date__c = today.addDays(3)
            ),
            // replied two days ago
            new Job_Application__c(
                Status__c = 'Replied',
                Applied_Date__c = today.addDays(-8),
                Last_Reply_Date__c = today.addDays(-2)
            ),
            // draft
            new Job_Application__c(Status__c = 'Draft Prepared')
        };

        DashboardController.Summary summary = DashboardController.getSummary();

        Assert.areEqual(3, summary.pendingVerification);
        Assert.areEqual(1, summary.shortlisted);
        Assert.areEqual(1, summary.draftsToReview);
        Assert.areEqual(3, summary.activeApplications);
        Assert.areEqual(2, summary.followUpsDue);
        Assert.areEqual(1, summary.followUpsThisWeek);
        Assert.areEqual(1, summary.repliesLast7Days);

        Map<String, Integer> byStatus = new Map<String, Integer>();
        for (DashboardController.StatusCount row : summary.statusCounts) {
            byStatus.put(row.status, row.total);
        }
        Assert.areEqual(2, byStatus.get('Applied'));
        Assert.areEqual(1, byStatus.get('Follow-up Due'));
        Assert.areEqual(1, byStatus.get('Replied'));
        Assert.areEqual(1, byStatus.get('Draft Prepared'));
        Assert.areEqual(0, byStatus.get('Offer'));
    }

    @IsTest
    static void reportsAutomationAndTestModeFlags() {
        JamsSettings.testOverride = new JAMS_Setting__mdt(Automation_Enabled__c = true, Test_Mode__c = false);
        DashboardController.Summary summary = DashboardController.getSummary();
        Assert.isTrue(summary.automationEnabled);
        Assert.isFalse(summary.testMode);

        JamsSettings.simulateMissingRecord = true;
        summary = DashboardController.getSummary();
        Assert.isFalse(summary.automationEnabled, 'Missing settings must read as automation off');
        Assert.isTrue(summary.testMode, 'Missing settings must read as test mode on');
    }
}
