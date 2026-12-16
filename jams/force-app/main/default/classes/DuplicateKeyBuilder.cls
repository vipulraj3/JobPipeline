/**
 * Builds the normalised keys that the unique Duplicate_Key__c fields rely on.
 * Pure functions: no SOQL, no DML.
 */
public with sharing class DuplicateKeyBuilder {

    // Job_Opening__c.Duplicate_Key__c is 100 characters long.
    public static final Integer OPENING_KEY_MAX = 100;

    public static String normalize(String value) {
        if (String.isBlank(value)) {
            return '';
        }
        return value.trim().toLowerCase().replaceAll('\\s+', ' ');
    }

    public static String forOpening(String companyName, String title, String location) {
        String key = normalize(companyName) + '|' + normalize(title) + '|' + normalize(location);
        return fit(key, OPENING_KEY_MAX);
    }

    public static String forApplication(Id openingId, String channel) {
        if (openingId == null) {
            return null;
        }
        String channelPart = String.isBlank(channel) ? 'unspecified' : normalize(channel);
        return String.valueOf(openingId) + '|' + channelPart;
    }

    // Keeps keys deterministic when they are too long: prefix + '#' + 40 hex characters of SHA-256.
    @TestVisible
    private static String fit(String key, Integer maxLength) {
        if (key.length() <= maxLength) {
            return key;
        }
        String digest = EncodingUtil.convertToHex(
            Crypto.generateDigest('SHA-256', Blob.valueOf(key))
        ).left(40);
        return key.left(maxLength - 41) + '#' + digest;
    }
}
