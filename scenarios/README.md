# End-to-end scenarios

`run_scenarios.py` drives a running backend through the main flows, the way the apps use it, and checks
each expected result (162 checks). Every run creates new users, so it can run again on the same database.

```
python scenarios/run_scenarios.py                 # http://localhost:8090
python scenarios/run_scenarios.py https://staging.example.com
```

It needs the dev server (it reads emails from `/dev-mail`), the seeded admin (`admin@local.test` / `admin12345`) and accounts that need review (the default; not
`app.accounts.auto-approve=true`). It prints PASS/FAIL per check, saves `last_results.json`, and exits 1 on
any failure.

| # | Scenario | What it checks |
|---|---|---|
| 1 | Sign up and review | New account waits; admin notified; reject with reason and note; user fixes and asks again; approved user told to start searching |
| 2 | Referrer onboarding | "nokia" finds "Nokia"; other case = same company; LinkedIn check approves the account; unique nickname (any case); InstaPay number + name in InstaPay's format |
| 3 | New company | Added company waits, found by search, hidden from the public list, flagged in the queue; admin can't rename to an existing name; renames and approves |
| 4 | Posting a job | Same job not duplicated; colleagues told; poster not; alerts: technology (whole word), company, role, "role AND company"; a colleague joins with their own price; anonymous referrer shows the nickname only |
| 5 | Asking for a referral | CV links must be https; not before approval; chosen CV + message reach the referrer; a point is charged; one active request per job; no InstaPay before payment |
| 6 | Chat | Phone numbers and emails hidden; both sides notified |
| 7 | Direct payment | Accept, referred (screenshot), interview, payment due with InstaPay number + name, paid with screenshot, confirmed, 20% commission, proof, admin confirms |
| 8 | Via platform | Rejection needs feedback and the job seeker sees it; pay the platform; admin confirms and pays out (300 − 25% = 225); request completed |
| 9 | Reports and blocking | Not before accept; admin and the reported person notified; block cuts access, login and sign-up; unblock and notify |
| 10 | Two roles | One login holds both roles and switches; unverified referrer can't post; admin can't switch |
| 11 | Security | 401 without a token; 403 (not 401) for non-admins on admin pages; no access to others' requests; no emails / InstaPay in public data; anonymous LinkedIn hidden; two refreshes at once both work |
| 12 | Email | Confirmation link (once, wrong link refused); forgot password (same answer for unknown emails); reset signs out every session; old password refused; owner emailed; change password needs the current one |
| 13 | Any profession | Categories cover engineering, finance, HR, healthcare...; post mechanical, civil, audit and software jobs with industry and skills; the company's industry carries over; filter by specialization, whole field, industry, skill and profession name; filters combine |
