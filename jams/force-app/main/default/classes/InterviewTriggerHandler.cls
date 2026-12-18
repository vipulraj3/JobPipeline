/**
 * Moves an application to "Interview" when a live interview is saved against it.
 * Bulk-safe: one query and one DML for the whole batch. Runs in user mode.
 *
 * Only applications already submitted (Applied, Follow-up Due, Replied) are moved.
 * Draft or approved ones are left alone, because the Interview status needs an
 * applied date, and later statuses (Offer, Rejected, Withdrawn, Closed) are never
 * moved backwards. Moving to Interview stops follow-ups through the existing
 * ApplicationLifecycle logic. This class never sends an email.
 */
public with sharing class InterviewTriggerHandler {
    private static final Set<String> PROMOTABLE_APPLICATION_STATUSES = new Set<String>{
        'Applied',
        'Follow-up Due',
        'Replied'
    };
    private static final Set<String> LIVE_INTERVIEW_STATUSES = new Set<String>{
        'Scheduled',
        'Rescheduled',
        'Completed'
    };

    public static void afterSave(List<Interview__c> interviews, Map<Id, Interview__c> oldMap) {
        Set<Id> applicationIds = new Set<Id>();
        for (Interview__c interview : interviews) {
            if (
                interview.Job_Application__c == null || !LIVE_INTERVIEW_STATUSES.contains(interview.Status__c)
            ) {
                continue;
            }
            Interview__c previous = oldMap == null ? null : oldMap.get(interview.Id);
            Boolean relevant =
                previous == null ||
                previous.Status__c != interview.Status__c ||
                previous.Job_Application__c != interview.Job_Application__c;
            if (relevant) {
                applicationIds.add(interview.Job_Application__c);
            }
        }
        if (applicationIds.isEmpty()) {
            return;
        }

        List<Job_Application__c> toUpdate = new List<Job_Application__c>();
        for (Job_Application__c application : [
            SELECT Id
            FROM Job_Application__c
            WHERE Id IN :applicationIds AND Status__c IN :PROMOTABLE_APPLICATION_STATUSES
            WITH USER_MODE
        ]) {
            toUpdate.add(new Job_Application__c(Id = application.Id, Status__c = 'Interview'));
        }
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, false, AccessLevel.USER_MODE);
        }
    }
}
