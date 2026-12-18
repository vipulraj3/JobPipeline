/**
 * Rule-based Match Score (0-100) for a job opening. No AI, no callouts, no emails. It only helps you sort.
 *
 *   Preferred company .......... +30   (list in the JAMS setting "Preferred Companies")
 *   Salesforce skills .......... +30   (Salesforce/Apex/LWC/SFDC in the title or skills; +15 if only in the description)
 *   Fresher fit ................ +20   (0-2 years; +10 when experience is not stated; 0 for senior titles or 3+ years)
 *   Location ................... Pune 15, Hyderabad 12, Bengaluru 10, Noida 8, Gurugram 6, Remote 5
 *   Resume fit ................. up to +15 for your other resume skills, +10 fresher-friendly,
 *                                -5 per specialist skill you don't have yet (see ResumeProfile)
 *
 * Capped at 40 (not a fresher fit): senior/lead/architect/manager titles, or 3+ years of experience.
 *   Years are read from the Experience fields, else from the title (e.g. "4-6years"), else from a description that mentions experience.
 * Cities written in the title (e.g. "...-Pune") count when the location is Other.
 *
 * Score 0 (not workable): remote jobs restricted to regions outside India, and onsite jobs outside India.
 * No score (left blank for your review): no location at all.
 */
public with sharing class JobScorer {
    public class Result {
        public Integer score;
        public List<String> reasons = new List<String>();
    }

    @TestVisible
    private static final Integer NOT_FRESHER_CAP = 40;

    private static final Map<String, Integer> CITY_POINTS = new Map<String, Integer>{
        'Pune' => 15,
        'Hyderabad' => 12,
        'Bengaluru' => 10,
        'Noida' => 8,
        'Gurugram' => 6
    };
    private static final List<String> SKILL_WORDS = new List<String>{
        'salesforce',
        'sfdc',
        'apex',
        'lwc',
        'lightning web'
    };
    private static final List<String> OPEN_TO_INDIA = new List<String>{
        'worldwide',
        'anywhere',
        'global',
        'india',
        'asia',
        'apac',
        'not stated'
    };
    private static final List<String> INDIAN_PLACES = new List<String>{
        'india',
        'mumbai',
        'chennai',
        'delhi',
        'kolkata',
        'ahmedabad',
        'kochi',
        'cochin',
        'coimbatore',
        'chandigarh',
        'jaipur',
        'indore',
        'nagpur',
        'vadodara',
        'thiruvananthapuram',
        'trivandrum',
        'bhubaneswar',
        'mysuru',
        'mysore',
        'lucknow',
        'visakhapatnam',
        'vizag',
        'navi mumbai',
        'thane',
        'pune',
        'hyderabad',
        'bengaluru',
        'bangalore',
        'noida',
        'gurugram',
        'gurgaon'
    };
    private static final Set<String> COMPANY_NOISE = new Set<String>{
        'limited',
        'ltd',
        'pvt',
        'private',
        'inc',
        'llc',
        'india',
        'corp',
        'corporation'
    };

    // Compiled once, not once per opening (see ResumeProfile for the same fix).
    private static final Pattern SENIOR_TITLE = Pattern.compile(
        '(?i)\\b(senior|sr|lead|principal|architect|manager|head|director|staff)\\b'
    );
    private static final Pattern YEARS = Pattern.compile(
        '(?i)(\\d{1,2})\\s*(?:\\+|\\s*(?:-|to)\\s*\\d{1,2})?\\s*(?:years?|yrs?)\\b'
    );
    private static final Pattern WHO_CAN_APPLY = Pattern.compile('Who can apply: ([^\\n]*)');
    private static final Pattern LISTED_LOCATION = Pattern.compile('Location \\(as listed\\): ([^\\n]*)');

    public static Set<String> currentPreferred() {
        Set<String> normalized = new Set<String>();
        for (String name : JamsSettings.preferredCompanies()) {
            String n = normalizeCompany(name);
            if (n != '') {
                normalized.add(n);
            }
        }
        return normalized;
    }

    public static Result evaluate(Job_Opening__c opening, String companyName, Set<String> preferred) {
        Result r = new Result();
        String location = opening.Location__c;
        String description = opening.Job_Description__c;
        if (String.isBlank(location)) {
            r.reasons.add('No location, so no score was given. Review it yourself.');
            return r;
        }

        Integer total = 0;
        if (location == 'Remote') {
            String who = whoCanApply(description);
            if (who != null && !containsAny(who.toLowerCase(), OPEN_TO_INDIA)) {
                r.score = 0;
                r.reasons.add('Remote, but only for candidates in: ' + who);
                return r;
            }
            total += 5;
            r.reasons.add('Remote and open to India (+5)');
        } else if (CITY_POINTS.containsKey(location)) {
            total += CITY_POINTS.get(location);
            r.reasons.add(location + ' (+' + CITY_POINTS.get(location) + ')');
        } else {
            String listed = listedLocation(description);
            if (listed != null && !containsAny(listed.toLowerCase(), INDIAN_PLACES)) {
                r.score = 0;
                r.reasons.add('Onsite outside India: ' + listed);
                return r;
            }
            String titleCity = cityInTitle(opening.Name);
            if (titleCity != null) {
                total += CITY_POINTS.get(titleCity);
                r.reasons.add(titleCity + ' in the title (+' + CITY_POINTS.get(titleCity) + ')');
            } else {
                r.reasons.add('Other location (+0)');
            }
        }

        if (isPreferred(companyName, preferred)) {
            total += 30;
            r.reasons.add('Preferred company (+30)');
        }

        String titleAndSkills = ((opening.Name == null ? '' : opening.Name) +
            ' ' +
            (opening.Skills_Required__c == null ? '' : opening.Skills_Required__c))
            .toLowerCase();
        if (containsAny(titleAndSkills, SKILL_WORDS)) {
            total += 30;
            r.reasons.add('Salesforce skills in title or skills (+30)');
        } else if (description != null && containsAny(description.toLowerCase(), SKILL_WORDS)) {
            total += 15;
            r.reasons.add('Salesforce mentioned in the description (+15)');
        }

        Decimal years = opening.Experience_Min__c != null
            ? opening.Experience_Min__c
            : opening.Experience_Max__c;
        if (years == null) {
            years = derivedYears(opening.Name, description);
        }
        Boolean seniorTitle = opening.Name != null && SENIOR_TITLE.matcher(opening.Name).find();
        if (years != null) {
            if (years <= 2) {
                total += 20;
                r.reasons.add('Fits 0-2 years (+20)');
            }
        } else if (!seniorTitle) {
            total += 10;
            r.reasons.add('Experience not stated (+10)');
        }

        ResumeProfile.Fit fit = ResumeProfile.evaluate(
            titleAndSkills + ' ' + (description == null ? '' : description)
        );
        if (fit.points != 0) {
            total += fit.points;
            r.reasons.addAll(fit.reasons);
        }

        r.score = Math.max(0, Math.min(total, 100));
        if ((seniorTitle || (years != null && years > 2)) && r.score > NOT_FRESHER_CAP) {
            r.score = NOT_FRESHER_CAP;
            r.reasons.add('Senior role or 3+ years: capped at ' + NOT_FRESHER_CAP);
        }
        return r;
    }

    private static String cityInTitle(String title) {
        String lower = title == null ? '' : title.toLowerCase();
        if (lower.contains('pune')) {
            return 'Pune';
        }
        if (lower.contains('hyderabad')) {
            return 'Hyderabad';
        }
        if (lower.contains('bengaluru') || lower.contains('bangalore')) {
            return 'Bengaluru';
        }
        if (lower.contains('noida')) {
            return 'Noida';
        }
        if (lower.contains('gurugram') || lower.contains('gurgaon')) {
            return 'Gurugram';
        }
        return null;
    }

    // Minimum years from the title ("4-6years", "5+ yrs"), else from a description that talks about experience.
    @TestVisible
    private static Decimal derivedYears(String title, String description) {
        Decimal fromTitle = yearsIn(title);
        if (fromTitle != null) {
            return fromTitle;
        }
        if (description != null && description.toLowerCase().contains('experience')) {
            return yearsIn(description.left(3000));
        }
        return null;
    }

    private static Decimal yearsIn(String text) {
        if (String.isBlank(text)) {
            return null;
        }
        Matcher m = YEARS.matcher(text);
        return m.find() ? Decimal.valueOf(m.group(1)) : null;
    }

    private static Boolean isPreferred(String companyName, Set<String> preferred) {
        String n = normalizeCompany(companyName);
        if (n == '' || preferred == null) {
            return false;
        }
        for (String p : preferred) {
            if (n == p || n.startsWith(p + ' ')) {
                return true;
            }
        }
        return false;
    }

    @TestVisible
    private static String normalizeCompany(String name) {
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

    private static Boolean containsAny(String text, List<String> words) {
        for (String word : words) {
            if (text.contains(word)) {
                return true;
            }
        }
        return false;
    }

    private static String whoCanApply(String description) {
        return firstGroup(description, WHO_CAN_APPLY);
    }

    private static String listedLocation(String description) {
        return firstGroup(description, LISTED_LOCATION);
    }

    private static String firstGroup(String text, Pattern compiled) {
        if (String.isBlank(text)) {
            return null;
        }
        Matcher m = compiled.matcher(text);
        if (m.find()) {
            String value = m.group(1).trim();
            return value == '' ? null : value;
        }
        return null;
    }
}
