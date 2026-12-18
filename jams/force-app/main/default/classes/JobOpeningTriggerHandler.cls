/**
 * Before-save logic for Job_Opening__c. Bulk-safe: one SOQL query per transaction.
 */
public with sharing class JobOpeningTriggerHandler {
    public static void prepare(List<Job_Opening__c> openings) {
        Set<Id> companyIds = new Set<Id>();
        for (Job_Opening__c opening : openings) {
            if (opening.Company__c != null) {
                companyIds.add(opening.Company__c);
            }
        }

        Map<Id, Company__c> companies = new Map<Id, Company__c>();
        if (!companyIds.isEmpty()) {
            companies = new Map<Id, Company__c>([SELECT Id, Name FROM Company__c WHERE Id IN :companyIds]);
        }

        Set<String> preferred = JobScorer.currentPreferred();

        for (Job_Opening__c opening : openings) {
            if (String.isBlank(opening.Status__c)) {
                opening.Status__c = 'Verification Pending';
            }
            if (opening.Date_Discovered__c == null) {
                opening.Date_Discovered__c = Date.today();
            }
            Company__c company = opening.Company__c == null ? null : companies.get(opening.Company__c);
            String companyName = company == null ? null : company.Name;
            opening.Duplicate_Key__c = DuplicateKeyBuilder.forOpening(
                companyName,
                opening.Name,
                opening.Location__c
            );
            if (opening.Match_Score__c == null) {
                opening.Match_Score__c = JobScorer.evaluate(opening, companyName, preferred).score;
            }
        }
    }
}
