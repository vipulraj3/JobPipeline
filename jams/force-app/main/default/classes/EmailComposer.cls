/**
 * Prepares (previews) an email for one application: picks the newest active template of the
 * chosen type, fills in the placeholders and checks the recruiter. It never sends anything and
 * never saves anything. It refuses, with a plain reason, when the recruiter is missing, opted out,
 * has no email address, or the address is not verified. It never invents an address.
 *
 * Placeholders it fills: Recruiter_First_Name, Company, Job_Title, Candidate_Name.
 * Candidate_Name is the name on the signed-in Salesforce user.
 */
public with sharing class EmailComposer {
    public class Preview {
        @AuraEnabled
        public Boolean ready = false;
        @AuraEnabled
        public String subject;
        @AuraEnabled
        public String body;
        @AuraEnabled
        public String recipient;
        @AuraEnabled
        public String problem;
        @AuraEnabled
        public List<String> notes = new List<String>();
    }

    @AuraEnabled
    public static Preview preview(Id applicationId, String templateType) {
        Preview result = new Preview();
        if (applicationId == null || String.isBlank(templateType)) {
            return fail(result, 'An application and a template type are required.');
        }

        List<Job_Application__c> apps = [
            SELECT
                Id,
                Resume_Version__c,
                Company__r.Name,
                Job_Opening__r.Name,
                Recruiter__r.Name,
                Recruiter__r.Email__c,
                Recruiter__r.Email_Verified__c,
                Recruiter__r.Opt_Out__c
            FROM Job_Application__c
            WHERE Id = :applicationId
            WITH USER_MODE
        ];
        if (apps.isEmpty()) {
            return fail(result, 'The application was not found.');
        }
        Job_Application__c app = apps[0];

        String reason = recruiterProblem(app);
        if (reason != null) {
            return fail(result, reason);
        }

        List<Email_Template__c> templates = [
            SELECT Subject__c, Body__c
            FROM Email_Template__c
            WHERE Template_Type__c = :templateType AND Active__c = TRUE
            WITH USER_MODE
            ORDER BY CreatedDate DESC, Id DESC
            LIMIT 1
        ];
        if (templates.isEmpty()) {
            return fail(result, 'There is no active "' + templateType + '" template.');
        }

        Map<String, String> values = valuesFor(app);
        try {
            result.subject = TemplateRenderer.renderSubject(templates[0].Subject__c, values);
            result.body = TemplateRenderer.render(templates[0].Body__c, values);
        } catch (TemplateRenderer.TemplateException e) {
            return fail(result, 'The template cannot be filled: ' + e.getMessage());
        }

        result.recipient = app.Recruiter__r.Email__c;
        if (app.Resume_Version__c == null) {
            result.notes.add('No resume is attached to this application.');
        }
        result.ready = true;
        return result;
    }

    // Shared with FollowUpPlanner so both apply exactly the same rules. No queries, no saving.
    // Needs Recruiter__r (Name, Email__c, Email_Verified__c, Opt_Out__c) to be loaded on the application.
    // Returns null when the recruiter may be emailed, otherwise the plain reason.
    public static String recruiterProblem(Job_Application__c app) {
        if (app.Recruiter__c == null) {
            return 'This application has no recruiter.';
        }
        if (app.Recruiter__r.Opt_Out__c == true) {
            return 'This recruiter has opted out of contact.';
        }
        if (String.isBlank(app.Recruiter__r.Email__c)) {
            return 'The recruiter has no email address.';
        }
        if (app.Recruiter__r.Email_Verified__c != true) {
            return 'The recruiter\'s email address is not verified.';
        }
        return null;
    }

    // The placeholder values for one application. Needs Company__r.Name, Job_Opening__r.Name
    // and Recruiter__r.Name to be loaded.
    public static Map<String, String> valuesFor(Job_Application__c app) {
        return new Map<String, String>{
            'Recruiter_First_Name' => firstName(app.Recruiter__r.Name),
            'Company' => app.Company__r?.Name,
            'Job_Title' => app.Job_Opening__r?.Name,
            'Candidate_Name' => UserInfo.getName()
        };
    }

    private static String firstName(String fullName) {
        if (String.isBlank(fullName)) {
            return null;
        }
        return fullName.trim().split(' ')[0];
    }

    private static Preview fail(Preview result, String problem) {
        result.ready = false;
        result.problem = problem;
        return result;
    }
}
