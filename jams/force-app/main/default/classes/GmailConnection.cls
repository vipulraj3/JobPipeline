/**
 * Checks whether the saved Gmail sign-in still works.
 * It only reads the signed-in mailbox's own profile; it never sends or changes anything,
 * and it never reads or logs tokens. Sending code added later should call isConnected()
 * first and stop when it returns false.
 */
public with sharing class GmailConnection {
    @TestVisible
    private static final String PROFILE_ENDPOINT = 'callout:Gmail_API/gmail/v1/users/me/profile';

    public class Status {
        @AuraEnabled
        public Boolean connected = false;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String message;
    }

    @AuraEnabled
    public static Status getStatus() {
        Status result = new Status();
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint(PROFILE_ENDPOINT);
            req.setMethod('GET');
            req.setTimeout(10000);
            HttpResponse res = new Http().send(req);
            Integer code = res.getStatusCode();
            if (code == 200) {
                result.connected = true;
                result.email = readEmail(res.getBody());
                result.message = 'Connected';
            } else if (code == 401 || code == 403) {
                result.message = 'Gmail rejected the saved sign-in (HTTP ' + code + '). Reconnect needed.';
            } else {
                result.message = 'Gmail returned HTTP ' + code + '. Try again later.';
            }
        } catch (CalloutException e) {
            result.message = 'Could not reach Gmail with the saved sign-in. Reconnect, or check your network.';
        }
        return result;
    }

    public static Boolean isConnected() {
        return getStatus().connected;
    }

    private static String readEmail(String body) {
        try {
            Object parsed = JSON.deserializeUntyped(body);
            if (parsed instanceof Map<String, Object>) {
                return (String) ((Map<String, Object>) parsed).get('emailAddress');
            }
        } catch (Exception e) {
            // A body we cannot read just means no email is shown.
        }
        return null;
    }
}
