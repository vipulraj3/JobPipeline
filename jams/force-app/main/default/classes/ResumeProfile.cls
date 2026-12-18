/**
 * Your resume as a list of skills, used by the Match Score to tell how well a posting fits you.
 * Apex, LWC and "Salesforce" itself are left out here because the Match Score already counts them.
 *
 *   Skills from your resume found in the posting ....... +3 each, up to +15
 *   Fresher-friendly wording (fresher, trainee, 0-1 yrs). +10
 *   Specialist skills not on your resume (CPQ, ...) .... -5 each, down to -10
 *   Non-Salesforce tech stacks (AWS, Python, React ...) -10 each, down to -30
 *
 * To change your profile, edit the two lists below. No AI, no callouts.
 */
public with sharing class ResumeProfile {
    @TestVisible
    private static final Integer POINTS_PER_SKILL = 3;
    @TestVisible
    private static final Integer MAX_SKILL_POINTS = 15;
    @TestVisible
    private static final Integer FRESHER_POINTS = 10;
    @TestVisible
    private static final Integer POINTS_PER_GAP = 5;
    @TestVisible
    private static final Integer MAX_GAP_POINTS = 10;
    @TestVisible
    private static final Integer POINTS_PER_OFF_STACK = 10;
    @TestVisible
    private static final Integer MAX_OFF_STACK_POINTS = 30;

    // Label => pattern (case-insensitive, whole words). From Vipul Raj's resume.
    private static final Map<String, String> RESUME_SKILLS = new Map<String, String>{
        'Triggers' => '\\btriggers?\\b',
        'SOQL/SOSL' => '\\b(soql|sosl)\\b',
        'Async Apex' => '\\b(batch apex|queueable|future methods?|scheduled apex|schedulable|asynchronous apex|async apex)\\b',
        'Test classes' => '\\b(test classes|unit tests?|code coverage)\\b',
        'Flows' => '\\b(flows?|flow builder|process automation)\\b',
        'Validation rules' => '\\bvalidation rules?\\b',
        'Approval processes' => '\\bapproval process(es)?\\b',
        'Security model' => '\\b(permission sets?|sharing rules?|owd|role hierarchy|sharing model|profiles and permissions)\\b',
        'Reports and dashboards' => '\\b(reports and dashboards|dashboards?|report builder|report types?)\\b',
        'Experience Cloud' => '\\b(experience cloud|community cloud|communities)\\b',
        'Lightning Data Service' => '\\blightning data service\\b',
        'REST integration' => '\\b(rest apis?|apex rest|restful|web services?|integrations?)\\b',
        'JSON' => '\\bjson\\b',
        'Postman' => '\\bpostman\\b',
        'JavaScript' => '\\b(javascript|js)\\b',
        'HTML/CSS' => '\\b(html5?|css3?)\\b',
        'Salesforce CLI' => '\\b(salesforce cli|sfdx|sf cli)\\b',
        'VS Code' => '\\b(vs ?code|visual studio code)\\b',
        'Git' => '\\b(git|github|gitlab|bitbucket)\\b',
        'Data Loader' => '\\b(data ?loader|data import wizard)\\b',
        'Admin certification' => '\\b(certified administrator|admin(istrator)? certification|adm ?201)\\b',
        'Platform Developer I' => '\\b(pd ?1|pd ?i|platform developer (i|1))\\b'
    };

    // Specialist skills you have not used yet. A posting built around them is a weaker fit for now.
    private static final Map<String, String> GAP_SKILLS = new Map<String, String>{
        'CPQ' => '\\b(cpq|revenue cloud)\\b',
        'OmniStudio/Vlocity' => '\\b(omnistudio|vlocity|omniscript)\\b',
        'Marketing Cloud' => '\\b(marketing cloud|pardot|account engagement|ampscript)\\b',
        'Commerce Cloud' => '\\b(commerce cloud|b2c commerce|sfcc)\\b',
        'MuleSoft' => '\\bmulesoft\\b',
        'Field Service' => '\\bfield service( lightning)?\\b',
        'CRM Analytics/Tableau' => '\\b(crm analytics|tableau|einstein analytics)\\b',
        'Industry clouds' => '\\b(health cloud|financial services cloud|fsc)\\b'
    };

    // Tech outside Salesforce. You work only on Salesforce, so a posting that asks for these is a poor fit.
    private static final Map<String, String> OFF_STACK_SKILLS = new Map<String, String>{
        'AWS' => '\\b(aws|amazon web services|ec2|cloudformation)\\b',
        'Azure' => '\\b(azure)\\b',
        'Google Cloud' => '\\b(gcp|google cloud)\\b',
        'Python' => '\\b(python|django|flask)\\b',
        '.NET/C#' => '(^|[^a-z])(\\.net|c#|asp\\.net)([^a-z]|$)',
        'Java backend' => '\\b(spring boot|j2ee|hibernate|java developer|java backend)\\b',
        'Node.js' => '\\b(node\\.?js|express\\.?js)\\b',
        'React/Angular/Vue' => '\\b(react(\\.?js)?|angular(js)?|vue(\\.?js)?)\\b',
        'DevOps' => '\\b(docker|kubernetes|terraform|jenkins|ansible)\\b',
        'Other CRM/ERP' => '\\b(servicenow|workday|sap|dynamics 365|hubspot|zoho)\\b'
    };

    private static final String FRESHER_PATTERN = '\\b(freshers?|trainee|graduate|entry[ -]level|campus|junior|0\\s*(-|to)\\s*[12]\\s*(years?|yrs?))\\b';

    public class Fit {
        public List<String> have = new List<String>();
        public List<String> gaps = new List<String>();
        public List<String> offStack = new List<String>();
        public Boolean fresherFriendly = false;
        public Integer points = 0;
        public List<String> reasons = new List<String>();
    }

    public static Fit evaluate(String text) {
        Fit f = new Fit();
        if (String.isBlank(text)) {
            return f;
        }
        String lower = text.left(20000).toLowerCase();
        f.have = found(lower, RESUME_PATTERNS);
        f.gaps = found(lower, GAP_PATTERNS);
        f.offStack = found(lower, OFF_STACK_PATTERNS);
        f.fresherFriendly = FRESHER.matcher(lower).find();

        if (!f.have.isEmpty()) {
            Integer p = Math.min(MAX_SKILL_POINTS, POINTS_PER_SKILL * f.have.size());
            f.points += p;
            f.reasons.add('Matches your resume: ' + String.join(f.have, ', ') + ' (+' + p + ')');
        }
        if (f.fresherFriendly) {
            f.points += FRESHER_POINTS;
            f.reasons.add('Open to freshers (+' + FRESHER_POINTS + ')');
        }
        if (!f.gaps.isEmpty()) {
            Integer p = Math.min(MAX_GAP_POINTS, POINTS_PER_GAP * f.gaps.size());
            f.points -= p;
            f.reasons.add(
                'Asks for skills not on your resume: ' + String.join(f.gaps, ', ') + ' (-' + p + ')'
            );
        }
        if (!f.offStack.isEmpty()) {
            Integer p = Math.min(MAX_OFF_STACK_POINTS, POINTS_PER_OFF_STACK * f.offStack.size());
            f.points -= p;
            f.reasons.add('Asks for non-Salesforce tech: ' + String.join(f.offStack, ', ') + ' (-' + p + ')');
        }
        return f;
    }

    // Compiled once per transaction, not once per record. Before this, every evaluate() call
    // compiled 41 regexes; a 200-record save compiled ~8,200 and risked the CPU limit.
    private static final Map<String, Pattern> RESUME_PATTERNS = compileAll(RESUME_SKILLS);
    private static final Map<String, Pattern> GAP_PATTERNS = compileAll(GAP_SKILLS);
    private static final Map<String, Pattern> OFF_STACK_PATTERNS = compileAll(OFF_STACK_SKILLS);
    private static final Pattern FRESHER = Pattern.compile(FRESHER_PATTERN);

    private static Map<String, Pattern> compileAll(Map<String, String> source) {
        Map<String, Pattern> compiled = new Map<String, Pattern>();
        for (String label : source.keySet()) {
            compiled.put(label, Pattern.compile(source.get(label)));
        }
        return compiled;
    }

    // Labels come back in a stable order so the reasons text does not shuffle between runs.
    private static List<String> found(String lower, Map<String, Pattern> patterns) {
        List<String> hits = new List<String>();
        List<String> labels = new List<String>(patterns.keySet());
        labels.sort();
        for (String label : labels) {
            if (patterns.get(label).matcher(lower).find()) {
                hits.add(label);
            }
        }
        return hits;
    }
}
