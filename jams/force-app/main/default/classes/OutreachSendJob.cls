/**
 * Sends queued outreach emails one per background job (each job makes exactly one Gmail call),
 * then queues itself for the rest.
 */
public with sharing class OutreachSendJob implements Queueable, Database.AllowsCallouts {

    private final List<Id> logIds;

    public OutreachSendJob(List<Id> logIds) {
        this.logIds = logIds == null ? new List<Id>() : logIds;
    }

    public void execute(QueueableContext context) {
        if (logIds.isEmpty()) {
            return;
        }
        OutreachSender.send(logIds[0]);
        List<Id> rest = new List<Id>();
        for (Integer i = 1; i < logIds.size(); i++) {
            rest.add(logIds[i]);
        }
        if (!rest.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new OutreachSendJob(rest));
        }
    }
}
