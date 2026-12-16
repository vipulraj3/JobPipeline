/**
 * Does one reply check in the background. It does nothing at all unless the setting
 * "Automation Enabled" is on, and it is checked again here, so switching automation off stops a
 * run that was already queued.
 *
 * Started only by ReplyCheckScheduler. A failure is written to the Integration Log
 * (error type only, never message text) and never thrown.
 */
public with sharing class ReplyCheckJob implements Queueable, Database.AllowsCallouts {

    @TestVisible
    private static ReplyDetector.Summary lastSummary;
    @TestVisible
    private static Boolean forceFailure = false;

    public void execute(QueueableContext context) {
        if (!JamsSettings.automationEnabled()) {
            return;
        }
        try {
            if (forceFailure) {
                throw new IllegalArgumentException('simulated failure');
            }
            lastSummary = ReplyDetector.run();
        } catch (Exception e) {
            Database.insert(
                new Integration_Log__c(
                    Source__c = 'Gmail Sync', Level__c = 'Error',
                    Message__c = ('Reply check job failed: ' + e.getTypeName()).left(250)
                ),
                false, AccessLevel.USER_MODE
            );
        }
    }
}
