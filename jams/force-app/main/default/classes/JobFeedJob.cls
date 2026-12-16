/**
 * One step of the daily job search: Remotive, then Adzuna, then the digest to your own mailbox.
 * Each step is its own background job because Salesforce does not allow a callout after saving data in
 * the same transaction. A failed step is logged (error type only, never keys) and the chain carries on.
 * Does nothing while the setting "Automation Enabled" is off. It never emails anyone but you,
 * never applies for anything and never touches an application.
 */
public with sharing class JobFeedJob implements Queueable, Database.AllowsCallouts {

    @TestVisible private static Boolean forceFailure = false;
    @TestVisible private static String lastMessage;

    private final String step;

    public JobFeedJob(String step) {
        this.step = step;
    }

    public void execute(QueueableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        try {
            if (forceFailure) {
                throw new IllegalArgumentException('simulated failure');
            }
            runStep(step);
        } catch (Exception e) {
            write('Error', 'Daily job search failed at ' + step + ': ' + e.getTypeName());
        }
        String next = nextStep(step);
        if (next != null && !Test.isRunningTest()) {
            System.enqueueJob(new JobFeedJob(next));
        }
    }

    @TestVisible
    private static void runStep(String step) {
        if (step == 'remotive') {
            lastMessage = RemotiveFeed.run().message;
        } else if (step == 'adzuna') {
            lastMessage = AdzunaFeed.run().message;
        } else if (step == 'digest') {
            lastMessage = JobDigest.sendNow().message;
        }
    }

    @TestVisible
    private static String nextStep(String step) {
        if (step == 'remotive') {
            return 'adzuna';
        }
        if (step == 'adzuna') {
            return 'digest';
        }
        return null;
    }

    private static void write(String level, String message) {
        Database.insert(
            new Integration_Log__c(Source__c = 'Other', Level__c = level, Message__c = message.left(250)),
            false, AccessLevel.USER_MODE
        );
    }
}
