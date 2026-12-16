/**
 * Reads the single JAMS_Setting__mdt record named Default.
 * Every getter has a safe fallback: automation OFF, test mode ON.
 */
public with sharing class JamsSettings {

    public static final String RECORD_NAME = 'Default';

    @TestVisible
    private static JAMS_Setting__mdt testOverride;

    // Lets tests simulate the Default record being missing from the org.
    @TestVisible
    private static Boolean simulateMissingRecord = false;

    private static JAMS_Setting__mdt current() {
        if (simulateMissingRecord) {
            return null;
        }
        if (testOverride != null) {
            return testOverride;
        }
        return JAMS_Setting__mdt.getInstance(RECORD_NAME);
    }

    public static Boolean automationEnabled() {
        return current()?.Automation_Enabled__c == true;
    }

    // A missing record keeps test mode on. A stored record's checkbox is always
    // true or false, so an explicit false turns test mode off.
    public static Boolean testMode() {
        return current()?.Test_Mode__c != false;
    }

    public static Integer dailySendCap() {
        return asInteger(current()?.Daily_Send_Cap__c, 20);
    }

    public static Integer firstFollowUpBusinessDays() {
        return asInteger(current()?.First_Follow_Up_Business_Days__c, 5);
    }

    public static Integer finalFollowUpCalendarDays() {
        return asInteger(current()?.Final_Follow_Up_Calendar_Days__c, 7);
    }

    public static Integer maxFollowUps() {
        return asInteger(current()?.Max_Follow_Ups__c, 2);
    }

    // Companies you prefer (one per line or comma separated). A blank or missing setting uses the built-in list.
    public static Set<String> preferredCompanies() {
        String raw = current()?.Preferred_Companies__c;
        if (String.isBlank(raw)) {
            raw = DEFAULT_PREFERRED_COMPANIES;
        }
        Set<String> names = new Set<String>();
        for (String part : raw.split('[,;\\n\\r]+')) {
            if (String.isNotBlank(part)) {
                names.add(part.trim());
            }
        }
        return names;
    }

    @TestVisible
    private static final String DEFAULT_PREFERRED_COMPANIES =
        'Accenture, Deloitte, Infosys, Tata Consultancy Services, TCS, Wipro, Cognizant, Capgemini, IBM, '
        + 'Salesforce, PwC, EY, KPMG, HCL Technologies, HCLTech, Tech Mahindra, Genpact, Oracle, Microsoft, '
        + 'Google, Amazon, Cisco, SAP, Adobe, Persistent Systems, LTIMindtree, Mphasis, NTT Data, Coforge';

    private static Integer asInteger(Decimal value, Integer fallback) {
        return value == null ? fallback : value.intValue();
    }
}
