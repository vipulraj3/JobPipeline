/**
 * Status-driven date logic for Job_Application__c. Bulk-safe: no SOQL, no DML.
 * Runs in the before-save trigger, so validation rules see the final values.
 */
public with sharing class ApplicationLifecycle {
    // Once an application reaches one of these, follow-ups must stop.
    private static final Set<String> STOP_STATUSES = new Set<String>{
        'Replied',
        'Interview',
        'Offer',
        'Rejected',
        'Withdrawn',
        'Closed'
    };

    public static void apply(List<Job_Application__c> applications, Map<Id, Job_Application__c> oldMap) {
        Integer firstFollowUpDays = JamsSettings.firstFollowUpBusinessDays();

        for (Job_Application__c application : applications) {
            Job_Application__c previous = (oldMap == null ||
                application.Id == null)
                ? null
                : oldMap.get(application.Id);
            Boolean statusChanged = previous == null || application.Status__c != previous.Status__c;
            if (!statusChanged) {
                continue;
            }

            if (application.Status__c == 'Applied') {
                markApplied(application, firstFollowUpDays);
            } else if (STOP_STATUSES.contains(application.Status__c)) {
                stopFollowUps(application);
            }
        }
    }

    private static void markApplied(Job_Application__c application, Integer firstFollowUpDays) {
        if (application.Applied_Date__c == null) {
            application.Applied_Date__c = Date.today();
        }
        if (application.Follow_Up_Count__c == null) {
            application.Follow_Up_Count__c = 0;
        }
        if (application.Next_Follow_Up_Date__c == null) {
            application.Next_Follow_Up_Date__c = BusinessDayCalculator.addBusinessDays(
                application.Applied_Date__c,
                firstFollowUpDays
            );
        }
    }

    private static void stopFollowUps(Job_Application__c application) {
        application.Next_Follow_Up_Date__c = null;
        application.Automated_Follow_Up_Enabled__c = false;
        if (application.Status__c == 'Replied' && application.Last_Reply_Date__c == null) {
            application.Last_Reply_Date__c = Date.today();
        }
    }
}
