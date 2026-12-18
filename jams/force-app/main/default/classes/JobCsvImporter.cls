/**
 * Imports job openings from CSV text: Preview first, then Import. Nothing here sends email or calls
 * any website. The CSV is parsed again on the server for the import, so the preview cannot be tampered with.
 *
 * Columns (first row, any order, case does not matter):
 *   Company*, Title*, Location, Min Experience, Max Experience, URL, Skills, Description (or Notes), Source
 * New openings keep the normal default status, Verification Pending, so each one is reviewed by a person.
 * Companies are matched by name (not case sensitive) and created when missing.
 * Limits: 200 rows and 100,000 characters per import.
 */
public with sharing class JobCsvImporter {
    @TestVisible
    private static final Integer MAX_ROWS = 200;
    @TestVisible
    private static final Integer MAX_CHARS = 100000;

    private static final Set<String> SOURCES = new Set<String>{
        'naukri',
        'linkedin',
        'company site',
        'referral',
        'alert email',
        'other'
    };

    public class Row {
        @AuraEnabled
        public Integer rowNumber;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String title;
        @AuraEnabled
        public String locationAsListed;
        @AuraEnabled
        public String location;
        @AuraEnabled
        public Integer experienceMin;
        @AuraEnabled
        public Integer experienceMax;
        @AuraEnabled
        public String url;
        @AuraEnabled
        public String skills;
        @AuraEnabled
        public String description;
        @AuraEnabled
        public String source;
        @AuraEnabled
        public List<String> problems = new List<String>();
        @AuraEnabled
        public Boolean duplicate = false;
        @AuraEnabled
        public Boolean ready = false;
        public String key;
    }

    public class Preview {
        @AuraEnabled
        public List<Row> rows = new List<Row>();
        @AuraEnabled
        public List<String> problems = new List<String>();
        @AuraEnabled
        public Integer readyCount = 0;
        @AuraEnabled
        public Integer duplicateCount = 0;
        @AuraEnabled
        public Integer invalidCount = 0;
    }

    public class ImportResult {
        @AuraEnabled
        public Integer created = 0;
        @AuraEnabled
        public Integer skippedDuplicates = 0;
        @AuraEnabled
        public Integer skippedInvalid = 0;
        @AuraEnabled
        public Integer failed = 0;
        @AuraEnabled
        public Integer companiesCreated = 0;
        @AuraEnabled
        public String message;
    }

    @AuraEnabled
    public static Preview preview(String csvText) {
        return build(csvText);
    }

    @AuraEnabled
    public static ImportResult importCsv(String csvText) {
        ImportResult result = new ImportResult();
        Preview p = build(csvText);
        if (!p.problems.isEmpty()) {
            result.message = p.problems[0];
            return result;
        }
        result.skippedDuplicates = p.duplicateCount;
        result.skippedInvalid = p.invalidCount;

        List<Row> ready = new List<Row>();
        for (Row r : p.rows) {
            if (r.ready) {
                ready.add(r);
            }
        }
        if (ready.isEmpty()) {
            result.message = 'Nothing to import: no row is ready.';
            return result;
        }

        // Companies: reuse by name, create the missing ones in one save.
        Map<String, String> displayByLower = new Map<String, String>();
        for (Row r : ready) {
            if (!displayByLower.containsKey(r.company.toLowerCase())) {
                displayByLower.put(r.company.toLowerCase(), r.company);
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
                    result.companiesCreated++;
                }
            }
            for (Company__c company : newCompanies) {
                if (company.Id != null) {
                    companyIds.put(company.Name.toLowerCase(), company.Id);
                }
            }
        }

        List<Job_Opening__c> openings = new List<Job_Opening__c>();
        for (Row r : ready) {
            Id companyId = companyIds.get(r.company.toLowerCase());
            if (companyId == null) {
                result.failed++;
                continue;
            }
            String description = r.description;
            if (r.location == 'Other' && String.isNotBlank(r.locationAsListed)) {
                description =
                    'Location (as listed): ' +
                    r.locationAsListed +
                    (String.isBlank(description) ? '' : '\n\n' + description);
            }
            openings.add(
                new Job_Opening__c(
                    Name = r.title,
                    Company__c = companyId,
                    Location__c = r.location,
                    Experience_Min__c = r.experienceMin,
                    Experience_Max__c = r.experienceMax,
                    Job_URL__c = r.url,
                    Skills_Required__c = r.skills,
                    Job_Description__c = description,
                    Source__c = r.source
                )
            );
        }
        if (!openings.isEmpty()) {
            for (Database.SaveResult saved : Database.insert(openings, false, AccessLevel.USER_MODE)) {
                if (saved.isSuccess()) {
                    result.created++;
                } else {
                    result.failed++;
                }
            }
        }
        result.message = result.created + ' opening(s) imported. They are marked Verification Pending.';
        return result;
    }

    private static Preview build(String csvText) {
        Preview p = new Preview();
        if (String.isBlank(csvText)) {
            p.problems.add('The CSV is empty.');
            return p;
        }
        if (csvText.length() > MAX_CHARS) {
            p.problems.add('The CSV is too large. Import at most 100,000 characters at a time.');
            return p;
        }
        List<List<String>> table = parseCsv(csvText);
        if (table.isEmpty()) {
            p.problems.add('The CSV is empty.');
            return p;
        }
        Map<String, Integer> columns = columnsOf(table[0]);
        if (!columns.containsKey('company') || !columns.containsKey('title')) {
            p.problems.add('The first row must name the columns, including Company and Title.');
            return p;
        }
        if (table.size() - 1 > MAX_ROWS) {
            p.problems.add('Too many rows. Import at most ' + MAX_ROWS + ' at a time.');
            return p;
        }

        Set<String> keysInFile = new Set<String>();
        for (Integer i = 1; i < table.size(); i++) {
            List<String> cells = table[i];
            Row r = new Row();
            r.rowNumber = i + 1;
            r.company = cell(cells, columns, 'company');
            r.title = cell(cells, columns, 'title');
            r.locationAsListed = cell(cells, columns, 'location');
            r.location = mapLocation(r.locationAsListed);
            r.url = cell(cells, columns, 'url');
            r.skills = cell(cells, columns, 'skills');
            r.description = cell(cells, columns, 'description');
            r.source = mapSource(cell(cells, columns, 'source'));
            validate(r, cells, columns);
            p.rows.add(r);
        }

        // Duplicates: against the org and inside the file itself.
        Set<String> keys = new Set<String>();
        for (Row r : p.rows) {
            if (r.problems.isEmpty()) {
                r.key = DuplicateKeyBuilder.forOpening(r.company, r.title, r.location);
                keys.add(r.key);
            }
        }
        Set<String> existingKeys = new Set<String>();
        if (!keys.isEmpty()) {
            for (Job_Opening__c existing : [
                SELECT Duplicate_Key__c
                FROM Job_Opening__c
                WHERE Duplicate_Key__c IN :keys
                WITH USER_MODE
            ]) {
                existingKeys.add(existing.Duplicate_Key__c);
            }
        }
        for (Row r : p.rows) {
            if (!r.problems.isEmpty()) {
                p.invalidCount++;
            } else if (existingKeys.contains(r.key) || keysInFile.contains(r.key)) {
                r.duplicate = true;
                p.duplicateCount++;
            } else {
                r.ready = true;
                p.readyCount++;
            }
            if (r.key != null) {
                keysInFile.add(r.key);
            }
        }
        return p;
    }

    private static void validate(Row r, List<String> cells, Map<String, Integer> columns) {
        if (String.isBlank(r.company)) {
            r.problems.add('Company is missing.');
        } else if (r.company.length() > 80) {
            r.problems.add('Company is longer than 80 characters.');
        }
        if (String.isBlank(r.title)) {
            r.problems.add('Title is missing.');
        } else if (r.title.length() > 80) {
            r.problems.add('Title is longer than 80 characters.');
        }
        if (
            String.isNotBlank(r.url) &&
            (r.url.length() > 255 || !Pattern.matches('^https?://[^\\s]+$', r.url))
        ) {
            r.problems.add('URL must start with http:// or https:// and have no spaces.');
        }
        r.experienceMin = whole(cell(cells, columns, 'min'), 9, 'Min Experience', r.problems);
        r.experienceMax = whole(cell(cells, columns, 'max'), 99, 'Max Experience', r.problems);
        if (r.experienceMin != null && r.experienceMax != null && r.experienceMax < r.experienceMin) {
            r.problems.add('Max Experience is below Min Experience.');
        }
    }

    private static Integer whole(String value, Integer upper, String label, List<String> problems) {
        if (String.isBlank(value)) {
            return null;
        }
        if (!Pattern.matches('^[0-9]{1,2}$', value) || Integer.valueOf(value) > upper) {
            problems.add(label + ' must be a whole number from 0 to ' + upper + '.');
            return null;
        }
        return Integer.valueOf(value);
    }

    @TestVisible
    private static String mapLocation(String listed) {
        if (String.isBlank(listed)) {
            return null;
        }
        String lower = listed.toLowerCase();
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

    @TestVisible
    private static String mapSource(String listed) {
        if (String.isBlank(listed) || !SOURCES.contains(listed.toLowerCase())) {
            return 'Other';
        }
        for (
            String known : new List<String>{
                'Naukri',
                'LinkedIn',
                'Company site',
                'Referral',
                'Alert email',
                'Other'
            }
        ) {
            if (known.toLowerCase() == listed.toLowerCase()) {
                return known;
            }
        }
        return 'Other';
    }

    private static Map<String, Integer> columnsOf(List<String> header) {
        Map<String, List<String>> aliases = new Map<String, List<String>>{
            'company' => new List<String>{ 'company', 'company name' },
            'title' => new List<String>{ 'title', 'job title', 'role', 'opening' },
            'location' => new List<String>{ 'location', 'city' },
            'min' => new List<String>{ 'min experience', 'experience min', 'min exp', 'minimum experience' },
            'max' => new List<String>{ 'max experience', 'experience max', 'max exp', 'maximum experience' },
            'url' => new List<String>{ 'url', 'link', 'job url', 'job link' },
            'skills' => new List<String>{ 'skills', 'skills required' },
            'description' => new List<String>{ 'description', 'job description', 'notes' },
            'source' => new List<String>{ 'source' }
        };
        Map<String, Integer> positions = new Map<String, Integer>();
        for (Integer i = 0; i < header.size(); i++) {
            String name = header[i] == null ? '' : header[i].trim().toLowerCase();
            for (String key : aliases.keySet()) {
                if (!positions.containsKey(key) && aliases.get(key).contains(name)) {
                    positions.put(key, i);
                }
            }
        }
        return positions;
    }

    private static String cell(List<String> cells, Map<String, Integer> columns, String key) {
        Integer position = columns.get(key);
        if (position == null || position >= cells.size() || cells[position] == null) {
            return null;
        }
        String value = cells[position].trim();
        return value == '' ? null : value;
    }

    // Standard CSV: commas, quoted fields, "" for a quote, line breaks inside quotes, CRLF, a leading BOM.
    @TestVisible
    private static List<List<String>> parseCsv(String text) {
        List<List<String>> rows = new List<List<String>>();
        List<String> row = new List<String>();
        List<Integer> field = new List<Integer>();
        Boolean inQuotes = false;
        Integer n = text.length();
        Integer i = text.length() > 0 && text.charAt(0) == 65279 ? 1 : 0;
        while (i < n) {
            Integer c = text.charAt(i);
            if (inQuotes) {
                if (c == 34) {
                    if (i + 1 < n && text.charAt(i + 1) == 34) {
                        field.add(34);
                        i++;
                    } else {
                        inQuotes = false;
                    }
                } else {
                    field.add(c);
                }
            } else if (c == 34) {
                inQuotes = true;
            } else if (c == 44) {
                row.add(String.fromCharArray(field));
                field = new List<Integer>();
            } else if (c == 10 || c == 13) {
                if (c == 13 && i + 1 < n && text.charAt(i + 1) == 10) {
                    i++;
                }
                row.add(String.fromCharArray(field));
                field = new List<Integer>();
                addUnlessBlank(rows, row);
                row = new List<String>();
            } else {
                field.add(c);
            }
            i++;
        }
        if (!field.isEmpty() || !row.isEmpty()) {
            row.add(String.fromCharArray(field));
            addUnlessBlank(rows, row);
        }
        return rows;
    }

    private static void addUnlessBlank(List<List<String>> rows, List<String> row) {
        for (String value : row) {
            if (String.isNotBlank(value)) {
                rows.add(row);
                return;
            }
        }
    }
}
