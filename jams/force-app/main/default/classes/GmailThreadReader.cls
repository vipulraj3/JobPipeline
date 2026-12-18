/**
 * Reads one Gmail thread (headers only, never message bodies) and says which messages are
 * the user's own and which came from someone else. Read-only: it sends nothing and changes nothing.
 *
 * Own messages are recognised by Gmail's SENT label, so no email address has to be guessed.
 * Tokens never pass through this class: the Named Credential adds them to the request.
 */
public with sharing class GmailThreadReader {
    public class ThreadMessage {
        public String messageId;
        public String rfc822Id;
        public String fromAddress;
        public String subject;
        public Datetime receivedAt;
        public Boolean isFromMe = false;
    }

    public class ReadResult {
        public Boolean ok = false;
        public Boolean needsReconnect = false;
        public String error;
        public List<ThreadMessage> messages = new List<ThreadMessage>();
    }

    private static final Pattern THREAD_ID = Pattern.compile('^[A-Za-z0-9]{1,64}$');
    private static final Pattern ANGLE_ADDRESS = Pattern.compile('<([^<>]+)>');

    public static ReadResult readThread(String threadId) {
        ReadResult out = new ReadResult();
        if (String.isBlank(threadId) || !THREAD_ID.matcher(threadId).matches()) {
            out.error = 'The Gmail thread id is missing or not valid.';
            return out;
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint(
            'callout:Gmail_API/gmail/v1/users/me/threads/' +
                threadId +
                '?format=metadata&metadataHeaders=From&metadataHeaders=Subject&metadataHeaders=Message-ID'
        );
        req.setMethod('GET');
        req.setTimeout(10000);

        HttpResponse res;
        try {
            res = new Http().send(req);
        } catch (CalloutException e) {
            out.error = 'Gmail could not be reached. Try again later.';
            return out;
        }

        Integer code = res.getStatusCode();
        if (code == 401 || code == 403) {
            out.needsReconnect = true;
            out.error = 'The Gmail connection needs to be renewed.';
            return out;
        }
        if (code == 404) {
            out.error = 'That Gmail thread was not found.';
            return out;
        }
        if (code != 200) {
            out.error = 'Gmail answered with an unexpected status (' + code + ').';
            return out;
        }

        try {
            parse(res.getBody(), out);
        } catch (Exception e) {
            out.messages = new List<ThreadMessage>();
            out.error = 'Gmail sent an answer that could not be read.';
            return out;
        }
        out.ok = true;
        return out;
    }

    private static void parse(String body, ReadResult out) {
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(body);
        List<Object> rawMessages = (List<Object>) root.get('messages');
        if (rawMessages == null) {
            return;
        }
        for (Object item : rawMessages) {
            Map<String, Object> raw = (Map<String, Object>) item;
            ThreadMessage msg = new ThreadMessage();
            msg.messageId = (String) raw.get('id');

            String internalDate = (String) raw.get('internalDate');
            if (String.isNotBlank(internalDate)) {
                msg.receivedAt = Datetime.newInstance(Long.valueOf(internalDate));
            }

            List<Object> labels = (List<Object>) raw.get('labelIds');
            if (labels != null) {
                for (Object label : labels) {
                    if ('SENT'.equals((String) label)) {
                        msg.isFromMe = true;
                    }
                }
            }

            Map<String, Object> payload = (Map<String, Object>) raw.get('payload');
            List<Object> headers = payload == null ? null : (List<Object>) payload.get('headers');
            if (headers != null) {
                for (Object h : headers) {
                    Map<String, Object> header = (Map<String, Object>) h;
                    String name = String.valueOf(header.get('name')).toLowerCase();
                    String value = (String) header.get('value');
                    if (name == 'from') {
                        msg.fromAddress = addressOnly(value);
                    } else if (name == 'subject') {
                        msg.subject = value;
                    } else if (name == 'message-id') {
                        msg.rfc822Id = value;
                    }
                }
            }
            out.messages.add(msg);
        }
    }

    @TestVisible
    private static String addressOnly(String fromHeader) {
        if (String.isBlank(fromHeader)) {
            return null;
        }
        Matcher m = ANGLE_ADDRESS.matcher(fromHeader);
        String address = m.find() ? m.group(1) : fromHeader;
        return address.trim().toLowerCase();
    }
}
