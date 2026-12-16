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

    private static Integer asInteger(Decimal value, Integer fallback) {
        return value == null ? fallback : value.intValue();
    }
}
