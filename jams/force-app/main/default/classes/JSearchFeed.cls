/**
 * Fetches Salesforce jobs in India from JSearch (OpenWeb Ninja), which reads Google for Jobs and so
 * covers listings that first appeared on LinkedIn, Naukri, Indeed and company career pages. Openings
 * are saved as Verification Pending, Source = JSearch, with the apply link JSearch gives.
 * It sends no email and applies to nothing.
 *
 * Your JSearch key lives only in the org setting "Job Feed Keys" (typed in Setup) and is sent in the
 * x-api-key header. It is never written to a log, an error message or a file. The free plan allows
 * 200 requests a month, so this makes one request per run and at most one run per 20 hours.
 */
public with sharing class JSearchFeed {
    @TestVisible
    private static final String BASE = 'https://api.openwebninja.com/jsearch/search-v2';
    @TestVisible
    private static final String QUERY = 'salesforce developer jobs in India';
    @TestVisible
    private static final Integer MAX_JOBS = 50;
    @TestVisible
    private static final Integer MIN_HOURS_BETWEEN_FETCHES = 20;
    @TestVisible
    private static final String LOG_PREFIX = 'JSearch fetch: ';
    @TestVisible
    private static final String RUN_KEY = 'feedrun:jsearch';
    @TestVisible
    private static final String SOURCE = 'JSearch';
    private static final String CREDIT = 'Source: JSearch by OpenWeb Ninja (Google for Jobs).';

    public static FeedOpeningSaver.Summary run() {
        FeedOpeningSaver.Summary s = new FeedOpeningSaver.Summary();
        // No key is read here. JSearch authenticates with a header, so the value lives in the
        // JAMS_JSearch external credential and the platform injects it at callout time; Apex
        // never holds it. JamsCredentials.jsearchKey() stays only as a configuration check.
        if (!namedCredentialReady()) {
            s.message =
                'The JSearch key is not set yet. Add the ApiKey parameter to the ' +
                'JAMS_JSearch external credential in Setup. Nothing was fetched.';
            return s;
        }
        if (FeedOpeningSaver.fetchedWithin(RUN_KEY, MIN_HOURS_BETWEEN_FETCHES)) {
            s.message =
                'JSearch was already fetched in the last ' +
                MIN_HOURS_BETWEEN_FETCHES +
                ' hours. Nothing was fetched.';
            return s;
        }

        HttpResponse res;
        try {
            res = send();
        } catch (Exception e) {
            FeedOpeningSaver.logRun(
                'Warning',
                RUN_KEY,
                LOG_PREFIX + 'could not reach JSearch (' + e.getTypeName() + ').'
            );
            s.message = 'Could not reach JSearch. Nothing was saved.';
            return s;
        }
        Integer code = res.getStatusCode();
        if (code != 200) {
            String advice = (code == 401 ||
                code == 403)
                ? ' Check the JSearch key in Setup.'
                : (code == 429 ? ' The monthly request limit may be used up.' : '');
            FeedOpeningSaver.logRun(
                'Warning',
                RUN_KEY,
                LOG_PREFIX + 'JSearch answered with status ' + code + '.' + advice
            );
            s.message = 'JSearch answered with status ' + code + '.' + advice + ' Nothing was saved.';
            return s;
        }
        s.fetched = true;

        List<FeedOpeningSaver.Candidate> candidates = parse(res.getBody(), s);
        s.matched = candidates.size();
        FeedOpeningSaver.save(candidates, SOURCE, CREDIT, s);

        s.message =
            s.created +
            ' new opening(s) saved from JSearch, ' +
            s.duplicates +
            ' already known, ' +
            s.invalid +
            ' skipped. They are marked Verification Pending.';
        FeedOpeningSaver.logRun('Info', RUN_KEY, LOG_PREFIX + s.message);
        return s;
    }

    @TestVisible
    private static Boolean credentialMissingOverride = false;

    /** True when the JAMS_JSearch named credential exists in this org. */
    private static Boolean namedCredentialReady() {
        if (credentialMissingOverride) {
            return false;
        }
        return ![SELECT Id FROM NamedCredential WHERE DeveloperName = 'JAMS_JSearch'].isEmpty();
    }

    @TestVisible
    private static HttpResponse send() {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(
            'callout:JAMS_JSearch/jsearch/search-v2' +
                '?query=' +
                EncodingUtil.urlEncode(QUERY, 'UTF-8') +
                '&country=in&date_posted=week'
        );
        req.setMethod('GET');
        // Resolved by the platform from the external credential; the literal below is a merge
        // field, not the key, so neither the key nor this class ever sees the secret.
        req.setHeader('x-api-key', '{!$Credential.JAMS_JSearch.ApiKey}');
        req.setHeader('Accept', 'application/json');
        req.setTimeout(30000);
        return new Http().send(req);
    }

    @TestVisible
    private static List<FeedOpeningSaver.Candidate> parse(String body, FeedOpeningSaver.Summary s) {
        List<FeedOpeningSaver.Candidate> found = new List<FeedOpeningSaver.Candidate>();
        Object root;
        try {
            root = JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return found;
        }
        if (!(root instanceof Map<String, Object>)) {
            return found;
        }
        Object data = ((Map<String, Object>) root).get('data');
        if (data instanceof Map<String, Object>) {
            data = ((Map<String, Object>) data).get('jobs');
        }
        if (!(data instanceof List<Object>)) {
            return found;
        }
        for (Object item : (List<Object>) data) {
            if (found.size() >= MAX_JOBS) {
                break;
            }
            if (!(item instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> job = (Map<String, Object>) item;
            FeedOpeningSaver.Candidate c = new FeedOpeningSaver.Candidate();
            c.title = FeedOpeningSaver.text(job.get('job_title'), 80);
            c.company = FeedOpeningSaver.text(job.get('employer_name'), 80);
            c.url = FeedOpeningSaver.text(job.get('job_apply_link'), 255);
            if (c.url == null || !c.url.startsWith('https://')) {
                c.url = FeedOpeningSaver.text(job.get('job_google_link'), 255);
            }
            c.snippet = FeedOpeningSaver.plain(FeedOpeningSaver.text(job.get('job_description'), 2000));
            c.contract = FeedOpeningSaver.text(job.get('job_employment_type'), 40);
            c.experienceMin = years(job.get('required_experience_years'));

            List<String> parts = new List<String>();
            for (String field : new List<String>{ 'job_city', 'job_state', 'job_country' }) {
                String part = FeedOpeningSaver.text(job.get(field), 60);
                if (part != null) {
                    parts.add(part);
                }
            }
            String place = parts.isEmpty()
                ? FeedOpeningSaver.text(job.get('job_location'), 200)
                : String.join(parts, ', ');
            Object remote = job.get('job_is_remote');
            if (remote instanceof Boolean && (Boolean) remote) {
                place = 'Remote' + (place == null ? '' : ', ' + place);
            }
            c.listedLocation = place == null ? null : place.left(200);
            c.location = FeedOpeningSaver.mapLocation(place);
            if (!FeedOpeningSaver.isComplete(c) || !FeedOpeningSaver.isRelevant(c)) {
                s.invalid++;
                continue;
            }
            found.add(c);
        }
        return found;
    }

    // JSearch gives years as a number, a numeric string, or an object with a minimum. Anything else is ignored.
    @TestVisible
    private static Decimal years(Object value) {
        if (value instanceof Map<String, Object>) {
            Map<String, Object> m = (Map<String, Object>) value;
            value = m.containsKey('min') ? m.get('min') : m.get('minimum');
        }
        if (
            value instanceof Decimal ||
            value instanceof Integer ||
            value instanceof Long ||
            value instanceof Double
        ) {
            return Decimal.valueOf(String.valueOf(value));
        }
        if (value instanceof String) {
            Matcher m = Pattern.compile('(\\d{1,2})').matcher((String) value);
            return m.find() ? Decimal.valueOf(m.group(1)) : null;
        }
        return null;
    }
}
