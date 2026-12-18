/**
 * Reads the job-feed API keys from the JAMS Credential record named "Default".
 *
 * Why a record and not a custom setting: a custom setting cannot hold an Encrypted Text field,
 * so the keys previously sat in plain Text, readable by anyone who could open Setup, appear in
 * reports and come back from the API. Encrypted Text needs a regular object, so this is one.
 *
 * Apex still receives the real value - encryption protects storage and the UI, not callers - so
 * a key read here must never be logged. Anything persisted goes through FeedOpeningSaver.redact().
 */
public with sharing class JamsCredentials {
    public static final String RECORD_NAME = 'Default';

    @TestVisible
    private static JAMS_Credential__c testOverride;

    private static JAMS_Credential__c cached;
    private static Boolean loaded = false;

    /** The single credential record, or null when it has not been created yet. */
    public static JAMS_Credential__c current() {
        if (testOverride != null) {
            return testOverride;
        }
        if (!loaded) {
            loaded = true;
            // SYSTEM_MODE on purpose, and the only place in JAMS that uses it.
            // These are app credentials, not user data. A feed runs as whoever scheduled it, so
            // under USER_MODE a background job would break for one user and work for another
            // depending on their field-level security -- and new fields deployed via the
            // Metadata API start with no FLS for anyone. Access is still gated: the object
            // permission is granted only through the JAMS_User permission set, nothing is
            // returned to a caller that could print it, and no key reaches a log (see
            // FeedOpeningSaver.redact).
            List<JAMS_Credential__c> rows = [
                SELECT Adzuna_App_Id__c, Adzuna_App_Key__c, Jooble_Key__c, JSearch_Key__c
                FROM JAMS_Credential__c
                WHERE Name = :RECORD_NAME
                WITH SYSTEM_MODE
                LIMIT 1
            ];
            cached = rows.isEmpty() ? null : rows[0];
        }
        return cached;
    }

    public static String adzunaAppId() {
        return trimmed(current()?.Adzuna_App_Id__c);
    }

    public static String adzunaAppKey() {
        return trimmed(current()?.Adzuna_App_Key__c);
    }

    public static String joobleKey() {
        return trimmed(current()?.Jooble_Key__c);
    }

    /** Only a fallback: JSearchFeed prefers the JAMS_JSearch named credential. */
    public static String jsearchKey() {
        return trimmed(current()?.JSearch_Key__c);
    }

    /** Lets a test start again from an empty cache. */
    @TestVisible
    private static void reset() {
        testOverride = null;
        cached = null;
        loaded = false;
    }

    private static String trimmed(String value) {
        return String.isBlank(value) ? null : value.trim();
    }
}
