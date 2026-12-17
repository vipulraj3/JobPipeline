# ADR 0004: Rule-based reply suggestions instead of an AI service

**Status:** Accepted

**Context:** Classifying recruiter replies helps, but sending email content to an outside AI
service adds cost, privacy questions and another credential.

**Decision:** Use a keyword-based classifier inside Salesforce. Results are suggestions only;
nothing changes unless you accept. Test-mode replies never change application status.

**Consequences:** Private and predictable, but less accurate than a language model; replies are
read from headers only, so many are "Other". An AI option can be added later behind the same
suggestion fields.
