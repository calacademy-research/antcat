# Release gate (AntCat)

May a pull request be merged to master? The same gate as AntWeb's (calacademy-research/antweb, `tools/release/`),
with AntCat's workflows. Road map step 5 (D5), 2026-11-19.

    python3 tools/release/gate.py PR_NUMBER [--no-review "reason"]

| # | Check | Passes when |
|---|---|---|
| 1 | ci | The `Main` workflow passed on the PR head. |
| 2 | staging | The newest `Deploy staging` run of a commit with the head's files (same git tree) succeeded and its end-to-end job ran and passed. A run that found staging held deployed nothing and does not count. A PR that changes only docs, specs, CI files or release tools needs no staging run. |
| 3 | review | The latest Claude review is for the head commit and starts "No blocking issues" (`--no-review "reason"` when there is none). |
| 4 | window | Not between 02:45 and 03:45 Pacific: antcat-export copies the database at 03:00 for AntWeb. |
| 5 | rollback | The PR text has a `Rollback:` line. |
| 6 | testfirst | A PR that changes code brings a test that failed on the code before the change (below), or Brian's account commented `Test-first: exempt <head sha> (Brian <date>: <words>)` for the head. Docs, specs, tests, VERSION and library updates that change only `Gemfile.lock` or `yarn.lock` (Dependabot) need nothing. |

`.github/workflows/release-gate.yml` runs the gate for every open pull request and writes the commit status
`release-gate` (green: GATE OPEN). It runs on PR events, after Main, Deploy staging, the end-to-end tests and the
Claude review, and every hour. The gate's code always comes from master (`pull_request_target`), so a PR cannot change
what writes its own status. Limit: a branch of this repository could add another workflow that writes a status
or a comment in the review's name with its own token (both come from the GitHub Actions app). Before the status
becomes a required check, changes to `.github/workflows/` should be limited to the maintainers (CODEOWNERS or a
ruleset, a repository setting); until then the gate relies on only maintainers pushing branches here. AntWeb's gate
has the same limit.

## Test first (check 6; Brian Fisher, 2026-12-05)

Joe Russack (CAS) reviewed the pull requests since October: the tests went in with the fixes, so nothing showed that a
test would have caught its bug (AntCat #1595, #1633 the Show my API key button). The rule, the same as AntWeb's check
11 (calacademy-research/antweb PR #427): write the test, watch it fail on the current code, then fix.

The **Test first** workflow (`.github/workflows/test-first.yml`, every PR to master; no secrets) runs
`tools/release/test_first.py` on base (where the PR leaves master) and head: the PR's added or changed specs
(`spec/**/*_spec.rb`, browser specs tagged `:js` included; each side with its own test database schema and assets;
one Solr, with the head's configset, for both), Python tests (`tools/**/test_*.py`) and shell tests (`spec/**/*_test.sh`), on a copy of base with the PR's
changed files under `spec/`, then on the head. At least one must fail on base and pass on the head. A test that fails
on both sides is listed as unjudged and is no evidence.

A library update that changes only `Gemfile.lock` or `yarn.lock` (Dependabot) needs no test: none could fail first,
and the full suite still runs on it (Brian, 2026-12-06). A change to the `Gemfile` or `package.json` is code.

Only examples that ran count: a spec file that does not load on base, or runs no example there, is unjudged, not
red (a support file that uses what only the head has would otherwise make every spec "fail first").

Known limits, to improve when they bite (review of #1643): a spec file is judged as a whole, so an existing spec
file that a PR touches, whose examples error on base only because a changed factory or support file uses what only
the head has, counts as failing first (judging per example, and counting only expectation failures, would close
this); and base runs against the head's Solr configset, so for a PR that changes the Solr schema, read the Test
first result with care. Pending examples (`skip`, `xit`) are ignored.

End-to-end tests (`e2e/`) need a site with the old code and are not run here: no PR's code ever runs against
production. A PR whose only test is an end-to-end test needs Brian's exemption until the gate can find a red run of it
on staging with master's code (AntWeb's gate does this; not built for AntCat yet).

The only way past is a comment on the PR from Brian's GitHub account (`bpescador`), one line:
`Test-first: exempt <head sha, 7 or more characters> (Brian 2026-12-05: <why>)`. It counts only for that commit: a
later push needs a new comment. Claude works through the same account and never writes that line unless Brian gave the
words in chat. A line in the PR text does not count (anyone who can edit the text could add it), nor does an edited
comment (others with write access can edit a comment): to change an exemption, Brian writes a new comment. His
comment re-runs the gate at once; the Test first run itself stays red, which does not matter: check 6 reads the
exemption, from master's code. If the gate does not pick up a comment (GitHub can mark a comment updated for other
reasons than an edit), post it again.

What this protects against, and what not: the Test first job runs the PR's own code (Gemfile, yarn, the specs), so a
PR written to cheat could forge its result. Like the rest of the gate, check 6 holds for pull requests from people who
may push branches here (the maintainers); it is a check on the work, not a security boundary.

The gate counts only Test first runs started by the pull request itself (not a run by hand, which takes any base). A
PR that changes `tools/release/test_first.py` or its workflow produces its own Test first result, so it passes check 6
only with Brian's exemption, written after reading the change.

Test first runs when a PR is opened, reopened or pushed to. A PR that was already open when the check was added has
no run of its head: push to it (or close and reopen it) to start one. A run started by hand does not count.

Run the check by hand: `python3 tools/release/test_first.py run --base $(git merge-base origin/master HEAD)` (add
`--rspec` in a full test setup: MySQL, Solr, Ruby, Node, Chrome, as in CI).

## Merging a pull request

1. CI (`Main`) green and the Claude review read.
2. Check the coordination board (AntWeb and AntCat chats share antcat-staging), then put the head on staging:
   `git push -f origin <head sha>:staging`. Deploy staging deploys it and runs the end-to-end tests.
3. `python3 tools/release/gate.py N`: GATE OPEN.
4. Merge: production deploys itself (`deploy-production.yml`, road map D4; `docs/data-flows.md` section 6). Until its
   key is set up, deploy by hand (`script/deploy`).

Tests: `python3 -m unittest tools/release/test_gate.py tools/release/test_test_first.py` (also in CI).
