/**
 * Fetches Salesforce jobs in India from Adzuna's official API and saves them as openings
 * (Verification Pending, Source = Adzuna). It sends no email and applies to nothing.
 *
 * Your Adzuna App ID and App Key live only in the org setting "Adzuna Credential" (typed in Setup).
 * Nothing this class writes to a record carries them: every log goes through
 * FeedOpeningSaver.redact(), and failures record the exception type only.
 *
 * CAVEAT, by design of Adzuna's API: it accepts credentials only as URL query parameters, so the
 * key IS present in the request URL. Salesforce records the endpoint of a direct HTTP callout in
 * the debug log under the CALLOUT category, so DO NOT run this org with CALLOUT debug logging on,
 * and do not share such a log. Removing this caveat means putting Adzuna behind a Named Credential
 * (as Gmail already is), which hides the resolved URL from debug logs.
 *
 * Each opening carries Adzuna's own link and a credit line.
 * At most one fetch per 20 hours. Callouts first, then saving.
 */
public with sharing class AdzunaFeed {
    @TestVisible
    private static final String BASE = 'https://api.adzuna.com/v1/api/jobs/in/search/1';
    @TestVisible
    private static final Integer MAX_JOBS = 50;
    @TestVisible
    private static final Integer MIN_HOURS_BETWEEN_FETCHES = 20;
    @TestVisible
    private static final String LOG_PREFIX = 'Adzuna fetch: ';
    // Written to Correlation_Id__c so the "already fetched?" guard can query for it directly.
    @TestVisible
    private static final String RUN_KEY = 'feedrun:adzuna';
    private static final List<String> SKILL_WORDS = new List<String>{ 'salesforce', 'sfdc', 'apex', 'lwc' };

    public class Summary {
        public Boolean fetched = false;
        public Integer matched = 0;
        public Integer created = 0;
        public Integer duplicates = 0;
        public Integer invalid = 0;
        public Integer failed = 0;
        public Integer companiesCreated = 0;
        public String message;
    }

    @TestVisible
    private class Candidate {
        public String company;
        public String title;
        public String url;
        public String location;
        public String listedLocation;
        public String contract;
        public String snippet;
        public String key;
    }

    public static Summary run() {
        Summary s = new Summary();
        String appId = JamsCredentials.adzunaAppId();
        String appKey = JamsCredentials.adzunaAppKey();
        if (String.isBlank(appId) || String.isBlank(appKey)) {
            s.message = 'Adzuna keys are not set yet. Enter them on the JAMS Credential record named Default. Nothing was fetched.';
            return s;
        }
        if (fetchedRecently()) {
            s.message =
                'Adzuna was already fetched in the last ' +
                MIN_HOURS_BETWEEN_FETCHES +
                ' hours. Nothing was fetched.';
            return s;
        }

        HttpResponse res;
        try {
            res = send(appId, appKey);
        } catch (Exception e) {
            write('Warning', LOG_PREFIX + 'could not reach Adzuna (' + e.getTypeName() + ').');
            s.message = 'Could not reach Adzuna. Nothing was saved.';
            return s;
        }
        Integer code = res.getStatusCode();
        if (code != 200) {
            String advice = (code == 401 || code == 403) ? ' Check the App ID and App Key in Setup.' : '';
            write('Warning', LOG_PREFIX + 'Adzuna answered with status ' + code + '.' + advice);
            s.message = 'Adzuna answered with status ' + code + '.' + advice + ' Nothing was saved.';
            return s;
        }
        s.fetched = true;

        List<Candidate> candidates = parse(res.getBody(), s);
        s.matched = candidates.size();
        saveAll(candidates, s);

        s.message =
            s.created +
            ' new opening(s) saved from Adzuna, ' +
            s.duplicates +
            ' already known, ' +
            s.invalid +
            ' skipped. They are marked Verification Pending.';
        write('Info', LOG_PREFIX + s.message);
        return s;
    }

    @TestVisible
    private static HttpResponse send(String appId, String appKey) {
        String url =
            BASE +
            '?app_id=' +
            EncodingUtil.urlEncode(appId, 'UTF-8') +
            '&app_key=' +
            EncodingUtil.urlEncode(appKey, 'UTF-8') +
            '&what=' +
            EncodingUtil.urlEncode('salesforce', 'UTF-8') +
            '&results_per_page=' +
            MAX_JOBS +
            '&sort_by=date&content-type=application/json';
        HttpRequest req = new HttpRequest();
        req.setEndpoint(url);
        req.setMethod('GET');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(20000);
        return new Http().send(req);
    }

    @TestVisible
    private static Boolean fetchedRecently() {
        return FeedOpeningSaver.fetchedWithin(RUN_KEY, MIN_HOURS_BETWEEN_FETCHES);
    }

    @TestVisible
    private static List<Candidate> parse(String body, Summary s) {
        List<Candidate> found = new List<Candidate>();
        Object root;
        try {
            root = JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return found;
        }
        if (
            !(root instanceof Map<String, Object>) ||
            !(((Map<String, Object>) root).get('results') instanceof List<Object>)
        ) {
            return found;
        }
        for (Object item : (List<Object>) ((Map<String, Object>) root).get('results')) {
            if (found.size() >= MAX_JOBS) {
                break;
            }
            if (!(item instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> job = (Map<String, Object>) item;
            Candidate c = new Candidate();
            c.title = text(job.get('title'), 80);
            c.url = text(job.get('redirect_url'), 255);
            c.company = job.get('company') instanceof Map<String, Object>
                ? text(((Map<String, Object>) job.get('company')).get('display_name'), 80)
                : null;
            c.snippet = plain(text(job.get('description'), 2000));
            c.contract = text(job.get('contract_time'), 40);
            String display;
            List<String> area = new List<String>();
            if (job.get('location') instanceof Map<String, Object>) {
                Map<String, Object> loc = (Map<String, Object>) job.get('location');
                display = text(loc.get('display_name'), 100);
                if (loc.get('area') instanceof List<Object>) {
                    for (Object a : (List<Object>) loc.get('area')) {
                        String part = text(a, 60);
                        if (part != null) {
                            area.add(part);
                        }
                    }
                }
            }
            String placeText = String.join(area, ', ') + (display == null ? '' : ', ' + display);
            c.listedLocation = placeText.left(200);
            c.location = mapLocation(placeText);
            if (
                c.title == null ||
                c.company == null ||
                c.url == null ||
                !Pattern.matches('^https://[^\\s]+$', c.url)
            ) {
                s.invalid++;
                continue;
            }
            // A title match, or Apex/LWC/SFDC in the snippet. A passing mention of "Salesforce" is not enough.
            String titleLower = c.title.toLowerCase();
            String snippetLower = c.snippet == null ? '' : c.snippet.toLowerCase();
            Boolean relevant = false;
            for (String word : SKILL_WORDS) {
                if (titleLower.contains(word)) {
                    relevant = true;
                }
            }
            for (String word : new List<String>{ 'apex', 'lwc', 'sfdc' }) {
                if (snippetLower.contains(word)) {
                    relevant = true;
                }
            }
            if (!relevant) {
                s.invalid++;
                continue;
            }
            found.add(c);
        }
        return found;
    }

    @TestVisible
    private static String mapLocation(String place) {
        String lower = place == null ? '' : place.toLowerCase();
        if (lower.contains('remote') || lower.contains('work from home') || lower.contains('wfh')) {
            return 'Remote';
        }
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
        return 'Other';
    }

    private static void saveAll(List<Candidate> candidates, Summary s) {
        if (candidates.isEmpty()) {
            return;
        }
        Set<String> keys = new Set<String>();
        for (Candidate c : candidates) {
            c.key = DuplicateKeyBuilder.forOpening(c.company, c.title, c.location);
            keys.add(c.key);
        }
        Set<String> known = new Set<String>();
        for (Job_Opening__c existing : [
            SELECT Duplicate_Key__c
            FROM Job_Opening__c
            WHERE Duplicate_Key__c IN :keys
            WITH USER_MODE
        ]) {
            known.add(existing.Duplicate_Key__c);
        }
        List<Candidate> fresh = new List<Candidate>();
        for (Candidate c : candidates) {
            if (known.contains(c.key)) {
                s.duplicates++;
            } else {
                known.add(c.key);
                fresh.add(c);
            }
        }
        if (fresh.isEmpty()) {
            return;
        }

        Map<String, String> displayByLower = new Map<String, String>();
        for (Candidate c : fresh) {
            if (!displayByLower.containsKey(c.company.toLowerCase())) {
                displayByLower.put(c.company.toLowerCase(), c.company);
            }
        }
        Map<String, Id> companyIds = new Map<String, Id>();
        for (Company__c existing : [
            SELECT Id, Name
            FROM Company__c
            WHERE Name IN :displayByLower.values()
            WITH USER_MODE
        ]) {
            companyIds.put(existing.Name.toLowerCase(), existing.Id);
        }
        List<Company__c> newCompanies = new List<Company__c>();
        for (String lower : displayByLower.keySet()) {
            if (!companyIds.containsKey(lower)) {
                newCompanies.add(new Company__c(Name = displayByLower.get(lower)));
            }
        }
        if (!newCompanies.isEmpty()) {
            for (Database.SaveResult saved : Database.insert(newCompanies, false, AccessLevel.USER_MODE)) {
                if (saved.isSuccess()) {
                    s.companiesCreated++;
                }
            }
            for (Company__c company : newCompanies) {
                if (company.Id != null) {
                    companyIds.put(company.Name.toLowerCase(), company.Id);
                }
            }
        }

        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Candidate c : fresh) {
            Id companyId = companyIds.get(c.company.toLowerCase());
            if (companyId == null) {
                s.failed++;
                continue;
            }
            String description =
                'Source: Adzuna (https://www.adzuna.in). Open the job link to read the original listing and apply there.' +
                '\nType: ' +
                (c.contract == null ? 'not stated' : c.contract);
            if (c.location == 'Other' && String.isNotBlank(c.listedLocation)) {
                description += '\nLocation (as listed): ' + c.listedLocation;
            }
            if (c.snippet != null) {
                description += '\n\n' + c.snippet;
            }
            openings.add(
                new Job_Opening__c(
                    Name = c.title,
                    Company__c = companyId,
                    Location__c = c.location,
                    Job_URL__c = c.url,
                    Job_Description__c = description,
                    Source__c = 'Adzuna'
                )
            );
        }
        if (!openings.isEmpty()) {
            for (Database.SaveResult saved : Database.insert(openings, false, AccessLevel.USER_MODE)) {
                if (saved.isSuccess()) {
                    s.created++;
                } else {
                    s.failed++;
                }
            }
        }
    }

    private static String text(Object value, Integer max) {
        if (value == null) {
            return null;
        }
        String t = String.valueOf(value).trim();
        return t == '' ? null : t.left(max);
    }

    private static String plain(String html) {
        if (html == null) {
            return null;
        }
        String t = html.replaceAll('<[^>]+>', ' ').replace('&amp;', '&').replace('&nbsp;', ' ');
        t = t.replaceAll('\\s+', ' ').trim();
        return t == '' ? null : t;
    }

    private static void write(String level, String message) {
        FeedOpeningSaver.log(level, message, RUN_KEY);
    }
}
