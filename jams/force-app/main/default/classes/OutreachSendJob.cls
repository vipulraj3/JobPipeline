/**
 * Sends queued outreach emails one per background job (each job makes exactly one Gmail call),
 * then queues itself for the rest.
 */
public with sharing class OutreachSendJob implements Queueable, Database.AllowsCallouts {
    // Mirrors JobFeedJob.forceFailure: lets a test drive the recovery branch below.
    @TestVisible
    private static Boolean forceFailure = false;

    private final List<Id> logIds;

    public OutreachSendJob(List<Id> logIds) {
        this.logIds = logIds == null ? new List<Id>() : logIds;
    }

    public void execute(QueueableContext context) {
        if (logIds.isEmpty()) {
            return;
        }
        try {
            if (forceFailure) {
                throw new IllegalArgumentException('simulated send failure');
            }
            OutreachSender.send(logIds[0]);
        } catch (Exception e) {
            // Never let one bad record strand the rest of the batch at 'Approved' with nothing
            // sent and nothing logged. Record it against this log id and carry on.
            Database.insert(
                new Integration_Log__c(
                    Source__c = 'Gmail Send',
                    Level__c = 'Error',
                    Message__c = ('Outreach send failed for log ' +
                        logIds[0] +
                        ': ' +
                        e.getTypeName() +
                        ': ' +
                        e.getMessage())
                        .left(250),
                    Correlation_Id__c = String.valueOf(logIds[0])
                ),
                false,
                AccessLevel.USER_MODE
            );
        }
        List<Id> rest = new List<Id>();
        for (Integer i = 1; i < logIds.size(); i++) {
            rest.add(logIds[i]);
        }
        // Same as JobFeedJob: Apex cannot chain a queueable from a queueable under test.
        // OutreachPlannerTest asserts the un-sent remainder stays 'Approved', which is the
        // batching contract this guard exists to make observable.
        if (
            !rest.isEmpty() &&
            !Test.isRunningTest() &&
            Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()
        ) {
            System.enqueueJob(new OutreachSendJob(rest));
        }
    }
}
