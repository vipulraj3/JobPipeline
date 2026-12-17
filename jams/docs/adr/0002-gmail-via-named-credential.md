# ADR 0002: Gmail through a Named Credential

**Status:** Accepted

**Context:** Gmail needs OAuth tokens. Storing or handling tokens in Apex or records risks leaks.

**Decision:** All Gmail calls use `callout:Gmail_API`. Salesforce stores and refreshes the tokens;
Apex never reads or logs them.

**Consequences:** No secrets in code or logs. While the Google app is in Testing mode, the token
expires about every 7 days and must be reconnected.
