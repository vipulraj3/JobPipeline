# Phase 26: Salesforce-only scoring

Kumar works only on Salesforce. The Match Score now lowers postings that ask for other tech stacks, so they no longer reach the outreach threshold (70).

- New in `ResumeProfile`: non-Salesforce tech costs -10 each, down to -30. This covers AWS, Azure, Google Cloud, Python, .NET/C#, Java backend (Spring Boot, J2EE), Node.js, React/Angular/Vue, DevOps tools and other CRM/ERP platforms.
- Java and plain SQL were removed from the resume skills, so they no longer add points. JavaScript, HTML and CSS stay because LWC uses them.
- Existing openings keep their old score until you rescore them with `scripts/apex/jams-rescore-openings.apex`.

## Communication Log page layout

`Communication_Log__c-Communication Log Layout` is rebuilt with these sections: Email (who, type, status, trial flag), Message (subject and full body in one column, so drafts are easy to read and edit), Reply Suggestion, Errors, Gmail Details, and System Information.
