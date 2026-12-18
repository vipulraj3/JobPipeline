/**
 * Rule-based reply classifier. It reads a subject and body and guesses what the reply means.
 * Pure logic: no SOQL, no DML, no callouts, no AI service. Its result is a suggestion only;
 * nothing in JAMS acts on it unless the user accepts it.
 */
public with sharing class ReplyClassifier {
    public static final String INTERVIEW = 'Interview invite';
    public static final String REJECTION = 'Rejection';
    public static final String OFFER = 'Offer';
    public static final String INFO = 'Info request';
    public static final String AUTO_REPLY = 'Auto-reply';
    public static final String OTHER = 'Other';

    // Checked in this order, so on a tie the earlier category wins.
    private static final List<String> PRIORITY = new List<String>{
        AUTO_REPLY,
        OFFER,
        REJECTION,
        INTERVIEW,
        INFO
    };

    private static final Map<String, List<String>> PHRASES = new Map<String, List<String>>{
        AUTO_REPLY => new List<String>{
            'out of office',
            'out of the office',
            'automatic reply',
            'auto-reply',
            'autoreply',
            'auto reply',
            'away from the office',
            'on annual leave',
            'limited access to email'
        },
        OFFER => new List<String>{
            'offer letter',
            'pleased to offer',
            'job offer',
            'offer of employment',
            'compensation package',
            'extend an offer',
            'welcome aboard'
        },
        REJECTION => new List<String>{
            'unfortunately',
            'not moving forward',
            'not be moving forward',
            'other candidates',
            'decided to proceed with',
            'position has been filled',
            'not been selected',
            'regret to inform',
            'will not be proceeding',
            'not to proceed',
            'not a fit'
        },
        INTERVIEW => new List<String>{
            'interview',
            'schedule a call',
            'your availability',
            'available for a call',
            'calendly',
            'next round',
            'technical round',
            'phone screen',
            'meet with',
            'time slot'
        },
        INFO => new List<String>{
            'could you share',
            'please share',
            'please send',
            'updated resume',
            'updated cv',
            'notice period',
            'expected ctc',
            'current ctc',
            'salary expectation',
            'portfolio'
        }
    };

    public class Result {
        public String category;
        public Integer confidence;
        public String reason;
    }

    public static Result classify(String subject, String body) {
        String text = ((subject == null ? '' : subject) + ' ' + (body == null ? '' : body)).toLowerCase();
        Result result = new Result();

        String best = null;
        List<String> bestHits = new List<String>();
        for (String category : PRIORITY) {
            List<String> hits = new List<String>();
            for (String phrase : PHRASES.get(category)) {
                if (text.contains(phrase)) {
                    hits.add(phrase);
                }
            }
            if (hits.size() > bestHits.size()) {
                best = category;
                bestHits = hits;
            }
        }

        if (best == null) {
            result.category = OTHER;
            result.confidence = 20;
            result.reason = 'No known phrases found.';
            return result;
        }
        result.category = best;
        result.confidence = Math.min(95, 50 + 15 * bestHits.size());
        result.reason = ('Matched: ' + String.join(bestHits, ', ')).left(255);
        return result;
    }

    /** The application status a category points to, or null when it points to none. */
    public static String applicationStatusFor(String category) {
        if (category == REJECTION) {
            return 'Rejected';
        }
        if (category == OFFER) {
            return 'Offer';
        }
        return null;
    }
}
