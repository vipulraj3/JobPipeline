/**
 * Before-save logic for Job_Application__c. Bulk-safe: one SOQL query per transaction.
 */
public with sharing class JobApplicationTriggerHandler {
    public static void prepare(List<Job_Application__c> applications) {
        Set<Id> openingIds = new Set<Id>();
        for (Job_Application__c application : applications) {
            if (application.Job_Opening__c != null) {
                openingIds.add(application.Job_Opening__c);
            }
        }

        Map<Id, Job_Opening__c> openings = new Map<Id, Job_Opening__c>();
        if (!openingIds.isEmpty()) {
            openings = new Map<Id, Job_Opening__c>(
                [SELECT Id, Company__c FROM Job_Opening__c WHERE Id IN :openingIds]
            );
        }

        for (Job_Application__c application : applications) {
            if (String.isBlank(application.Status__c)) {
                application.Status__c = 'Draft Prepared';
            }
            Job_Opening__c opening = application.Job_Opening__c == null
                ? null
                : openings.get(application.Job_Opening__c);
            if (opening != null && application.Company__c == null) {
                application.Company__c = opening.Company__c;
            }
            application.Duplicate_Key__c = DuplicateKeyBuilder.forApplication(
                application.Job_Opening__c,
                application.Channel__c
            );
        }
    }
}
