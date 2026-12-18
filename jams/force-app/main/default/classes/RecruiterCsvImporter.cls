/**
 * Imports hiring managers from CSV text with the columns name, email and company (any order,
 * any extra columns ignored). Each valid row becomes a Recruiter with source "Other", linked to an
 * existing company with the same name (Ltd/Pvt/India ignored) or a new one.
 * Addresses already in JAMS are skipped. It sends nothing.
 *
 * Imported managers are NOT verified. Outreach only emails a recruiter whose Email Verified box is
 * ticked, and ticking it is a deliberate per-record act: checking that the address is real and that
 * contacting this person is appropriate. The importer cannot do either, so it must not claim to.
 */
public with sharing class RecruiterCsvImporter {
    @TestVisible
    private static final Integer MAX_ROWS = 500;
    private static final Pattern EMAIL_PATTERN = Pattern.compile(
        '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$'
    );

    public class Result {
        @AuraEnabled
        public Integer created = 0;
        @AuraEnabled
        public Integer duplicates = 0;
        @AuraEnabled
        public Integer invalid = 0;
        @AuraEnabled
        public Integer companiesCreated = 0;
        @AuraEnabled
        public List<String> problems = new List<String>();
        @AuraEnabled
        public String message;
    }

    private class Row {
        Integer line;
        String name;
        String email;
        String company;
    }

    public static Result importCsv(String csvText) {
        Result r = new Result();
        if (String.isBlank(csvText)) {
            r.message = 'The file is empty.';
            return r;
        }
        List<List<String>> table = parse(csvText);
        if (table.isEmpty()) {
            r.message = 'The file is empty.';
            return r;
        }

        Integer nameCol = -1;
        Integer emailCol = -1;
        Integer companyCol = -1;
        List<String> header = table[0];
        for (Integer i = 0; i < header.size(); i++) {
            String h = header[i].toLowerCase().trim();
            if (emailCol < 0 && h.contains('mail')) {
                emailCol = i;
            } else if (
                companyCol < 0 && (h.contains('company') || h.contains('organi') || h.contains('employer'))
            ) {
                companyCol = i;
            } else if (nameCol < 0 && h.contains('name')) {
                nameCol = i;
            }
        }
        if (nameCol < 0 || emailCol < 0 || companyCol < 0) {
            r.message = 'The first row must be a header with name, email and company columns.';
            return r;
        }
        if (table.size() - 1 > MAX_ROWS) {
            r.message = 'The file has more than ' + MAX_ROWS + ' rows. Split it into smaller files.';
            return r;
        }

        List<Row> rows = new List<Row>();
        Set<String> seen = new Set<String>();
        for (Integer i = 1; i < table.size(); i++) {
            List<String> cells = table[i];
            if (isBlankRow(cells)) {
                continue;
            }
            Row row = new Row();
            row.line = i + 1;
            row.name = cell(cells, nameCol);
            row.email = cell(cells, emailCol) == null ? null : cell(cells, emailCol).toLowerCase();
            row.company = cell(cells, companyCol);
            String problem = row.name == null
                ? 'name is missing'
                : row.company == null
                      ? 'company is missing'
                      : (row.email == null || !EMAIL_PATTERN.matcher(row.email).matches())
                            ? 'email is not valid'
                            : null;
            if (problem != null) {
                r.invalid++;
                addProblem(r, 'Row ' + row.line + ': ' + problem + '.');
                continue;
            }
            if (seen.contains(row.email)) {
                r.duplicates++;
                continue;
            }
            seen.add(row.email);
            rows.add(row);
        }
        if (rows.isEmpty()) {
            r.message = summary(r);
            return r;
        }

        Set<String> known = new Set<String>();
        for (Recruiter__c existing : [
            SELECT Email__c
            FROM Recruiter__c
            WHERE Email__c IN :seen
            WITH USER_MODE
        ]) {
            known.add(existing.Email__c.toLowerCase());
        }
        List<Row> fresh = new List<Row>();
        for (Row row : rows) {
            if (known.contains(row.email)) {
                r.duplicates++;
            } else {
                fresh.add(row);
            }
        }
        if (fresh.isEmpty()) {
            r.message = summary(r);
            return r;
        }

        Map<String, Id> companyByKey = new Map<String, Id>();
        for (Company__c c : [
            SELECT Id, Name
            FROM Company__c
            WITH USER_MODE
            ORDER BY CreatedDate ASC
            LIMIT 10000
        ]) {
            String key = OutreachConfig.normalizeCompany(c.Name);
            if (key != '' && !companyByKey.containsKey(key)) {
                companyByKey.put(key, c.Id);
            }
        }
        Map<String, Company__c> newCompanies = new Map<String, Company__c>();
        for (Row row : fresh) {
            String key = OutreachConfig.normalizeCompany(row.company);
            if (key == '') {
                key = row.company.toLowerCase();
            }
            if (!companyByKey.containsKey(key) && !newCompanies.containsKey(key)) {
                newCompanies.put(key, new Company__c(Name = row.company.left(80)));
            }
        }
        if (!newCompanies.isEmpty()) {
            List<String> keys = new List<String>(newCompanies.keySet());
            List<Company__c> toInsert = new List<Company__c>();
            for (String key : keys) {
                toInsert.add(newCompanies.get(key));
            }
            List<Database.SaveResult> saved = Database.insert(toInsert, false, AccessLevel.USER_MODE);
            for (Integer i = 0; i < saved.size(); i++) {
                if (saved[i].isSuccess()) {
                    r.companiesCreated++;
                    companyByKey.put(keys[i], saved[i].getId());
                }
            }
        }

        List<Recruiter__c> recruiters = new List<Recruiter__c>();
        List<Row> pending = new List<Row>();
        for (Row row : fresh) {
            String key = OutreachConfig.normalizeCompany(row.company);
            Id companyId = companyByKey.get(key == '' ? row.company.toLowerCase() : key);
            if (companyId == null) {
                r.invalid++;
                addProblem(r, 'Row ' + row.line + ': the company could not be saved.');
                continue;
            }
            recruiters.add(
                new Recruiter__c(
                    Name = row.name.left(80),
                    Email__c = row.email,
                    Company__c = companyId,
                    // NOT verified. Email_Verified__c is the only gate between outreach and a real
                    // person's inbox; a format regex is not verification. Tick it per record once
                    // you have actually confirmed the address.
                    Email_Verified__c = false,
                    Email_Source__c = 'Other'
                )
            );
            pending.add(row);
        }
        List<Database.SaveResult> results = Database.insert(recruiters, false, AccessLevel.USER_MODE);
        for (Integer i = 0; i < results.size(); i++) {
            if (results[i].isSuccess()) {
                r.created++;
            } else {
                r.invalid++;
                addProblem(r, 'Row ' + pending[i].line + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
        r.message = summary(r) + verifyReminder(r);
        return r;
    }

    @TestVisible
    private static String verifyReminder(Result r) {
        return r.created == 0
            ? ''
            : ' They are not verified yet: tick "Email Verified" on each one you have checked before outreach can email it.';
    }

    private static String summary(Result r) {
        return r.created +
            ' hiring manager(s) added, ' +
            r.duplicates +
            ' already known, ' +
            r.invalid +
            ' row(s) skipped.';
    }

    private static void addProblem(Result r, String problem) {
        if (r.problems.size() < 20) {
            r.problems.add(problem);
        }
    }

    private static String cell(List<String> cells, Integer index) {
        if (index >= cells.size()) {
            return null;
        }
        String v = cells[index].trim();
        return v == '' ? null : v;
    }

    private static Boolean isBlankRow(List<String> cells) {
        for (String c : cells) {
            if (String.isNotBlank(c)) {
                return false;
            }
        }
        return true;
    }

    /** Small CSV reader: commas, double quotes, "" inside quotes, CRLF or LF line ends. */
    @TestVisible
    private static List<List<String>> parse(String text) {
        List<List<String>> rows = new List<List<String>>();
        List<String> row = new List<String>();
        String field = '';
        Boolean quoted = false;
        String body = text.replace('\r\n', '\n').replace('\r', '\n');
        if (body.startsWith('\uFEFF')) {
            body = body.substring(1);
        }
        Integer n = body.length();
        for (Integer i = 0; i < n; i++) {
            String ch = body.substring(i, i + 1);
            if (quoted) {
                if (ch == '"') {
                    if (i + 1 < n && body.substring(i + 1, i + 2) == '"') {
                        field += '"';
                        i++;
                    } else {
                        quoted = false;
                    }
                } else {
                    field += ch;
                }
            } else if (ch == '"') {
                quoted = true;
            } else if (ch == ',') {
                row.add(field);
                field = '';
            } else if (ch == '\n') {
                row.add(field);
                rows.add(row);
                row = new List<String>();
                field = '';
            } else {
                field += ch;
            }
        }
        if (field != '' || !row.isEmpty()) {
            row.add(field);
            rows.add(row);
        }
        return rows;
    }
}
