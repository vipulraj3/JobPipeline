/**
 * Reads the Outreach Setting (Setup, Custom Settings). Safe defaults: outreach OFF, trial mode
 * (emails go to your test recipient), 10 a day, Match Score 70+, follow-up after 3 working days.
 */
public with sharing class OutreachConfig {
    @TestVisible
    private static Outreach_Setting__c testOverride;

    private static final Set<String> COMPANY_NOISE = new Set<String>{
        'limited',
        'ltd',
        'pvt',
        'private',
        'inc',
        'llc',
        'llp',
        'india',
        'corp',
        'corporation',
        'co',
        'the'
    };

    private static Outreach_Setting__c current() {
        return testOverride != null ? testOverride : Outreach_Setting__c.getOrgDefaults();
    }

    public static Boolean enabled() {
        return current()?.Enabled__c == true;
    }

    public static Boolean realRecipients() {
        return current()?.Send_To_Real_Recipients__c == true;
    }

    public static Integer dailyLimit() {
        return bounded(current()?.Daily_Limit__c, 10, 1, 20);
    }

    public static Integer minScore() {
        return bounded(current()?.Min_Score__c, 70, 0, 100);
    }

    public static Integer followUpDays() {
        return bounded(current()?.Follow_Up_Working_Days__c, 3, 1, 30);
    }

    /** The JAMS test recipient (JAMS Test Setting), used in trial mode. Null when not set. */
    public static String testRecipient() {
        String value = JAMS_Test_Setting__c.getOrgDefaults()?.Test_Recipient__c;
        return String.isBlank(value) ? null : value.trim();
    }

    /** "Infosys Limited", "INFOSYS LTD." and "Infosys" all become "infosys". */
    public static String normalizeCompany(String name) {
        if (String.isBlank(name)) {
            return '';
        }
        List<String> kept = new List<String>();
        for (String token : name.toLowerCase().replaceAll('[^a-z0-9 ]', ' ').split(' ')) {
            if (token != '' && !COMPANY_NOISE.contains(token)) {
                kept.add(token);
            }
        }
        return String.join(kept, ' ');
    }

    /** True when two company names refer to the same company ("infosys" and "infosys bpm" do not). */
    public static Boolean sameCompany(String a, String b) {
        String x = normalizeCompany(a);
        String y = normalizeCompany(b);
        return x != '' && x == y;
    }

    private static Integer bounded(Decimal value, Integer fallback, Integer low, Integer high) {
        Integer v = value == null ? fallback : value.intValue();
        return Math.max(low, Math.min(high, v));
    }
}
