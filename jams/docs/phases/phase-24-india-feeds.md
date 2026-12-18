# Phase 24: India job sources and resume match

## What it adds

| Piece              | What it does                                                                                                                                                                                                                          |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `JoobleFeed`       | Jooble's official REST API, India (`in.jooble.org`), keywords "salesforce developer", location India, up to 50 jobs. Source = Jooble.                                                                                                 |
| `JSearchFeed`      | JSearch by OpenWeb Ninja (Google for Jobs), `country=in`, jobs from the last week. Covers listings first posted on LinkedIn, Naukri, Indeed and company career pages. One request per run (free plan: 200 a month). Source = JSearch. |
| `FeedOpeningSaver` | Shared relevance check, city mapping, duplicate skip and save for the two new feeds.                                                                                                                                                  |
| `ResumeProfile`    | Your resume as skills. Adds up to +15 for resume skills found in a posting (3 each), +10 for fresher wording, and -5 per specialist skill you don't have yet (down to -10).                                                           |
| `JobScorer`        | Match Score now includes the resume fit. Existing rules and the senior cap of 40 are unchanged.                                                                                                                                       |
| `Job_Feed_Key__c`  | Hierarchy custom setting "Job Feed Keys" holding your Jooble and JSearch keys. Typed in Setup only.                                                                                                                                   |
| Remote sites       | `https://in.jooble.org`, `https://api.openwebninja.com`                                                                                                                                                                               |
| `Source__c`        | New values Jooble and JSearch.                                                                                                                                                                                                        |

Daily chain: Remotive, Adzuna, Jooble, JSearch, then the digest. Jooble and JSearch failures are retried like Remotive and Adzuna.

## Rules kept

- Keys never reach a log, an error message, a screen or git. Jooble puts the key in the URL path, so the URL is never logged. JSearch sends it in the `x-api-key` header.
- Each feed fetches at most once per 20 hours.
- New openings are Verification Pending. Nothing is applied to and no one is emailed.
- No scraping. Naukri, LinkedIn and Indeed have no public job API, so they are reached only through JSearch (Google for Jobs).

## Setup after deploy

1. Get a Jooble key at https://in.jooble.org/api/about and a JSearch key at https://www.openwebninja.com (JSearch API, free plan).
2. Setup, Custom Settings, Job Feed Keys, Manage, New (org default). Paste both keys. Save.
3. Test once from Developer Console (Execute Anonymous):
   `System.debug(LoggingLevel.ERROR, 'TAG ' + JoobleFeed.run().message);`
   `System.debug(LoggingLevel.ERROR, 'TAG ' + JSearchFeed.run().message);`

## Changing your profile

Edit the `RESUME_SKILLS` and `GAP_SKILLS` lists in `ResumeProfile.cls` when your skills change (for example after PD1, or once you learn CPQ). Scores are filled only when an opening is first saved, so older openings keep their score.
