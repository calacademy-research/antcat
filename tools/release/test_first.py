#!/usr/bin/env python3
"""Test first: a pull request that changes code must bring a test that FAILS on the code before the change.

    python3 tools/release/test_first.py plan --base SHA [--head SHA] [--exempt-file F] [--json out.json]
    python3 tools/release/test_first.py run  --base SHA [--head SHA] [--exempt-file F] [--json out.json] [--rspec]

Brian Fisher, 2026-12-05, after Joe Russack's review of the AntWeb and AntCat pull requests since October: the tests
went in with the fixes, so nothing showed they would have caught the bugs (his AntCat cases: #1595 and #1633, the
Show my API key button). The same rule as AntWeb's release gate check 11 (calacademy-research/antweb PR #427,
tools/release/test_first.py), with AntCat's tests. Release gate check 6 (tools/release/README.md).

The rule, for base = where the PR leaves master and head = the PR head:
  * A PR that changes code (anything but docs, release notes, tests and VERSION: needs_test) needs at least one test,
    added or changed in base..head, that is RED on base and GREEN on head.
  * The only way past is Brian's word in a PR comment from his GitHub account (BRIAN_LOGIN), one line:
        Test-first: exempt <head sha, 7 or more characters> (Brian 2026-12-05: <his words>)
    The sha ties it to one commit: a later push needs a new comment. Claude works through the same account and never
    writes that line unless Brian gave the words in chat.

What runs here (the Test first workflow, .github/workflows/test-first.yml):
  * RSpec (spec/**/*_spec.rb, browser specs tagged :js included): --rspec. Each side is a full test setup (bundle,
    yarn, the test database loaded from that side's db/schema.rb, assets built, Solr), then one rspec run of the
    changed spec files; a file is red when an example in it failed, was pending or it did not load.
  * Python tests (tools/**/test_*.py): as a script when the file has a __main__ block, otherwise python3 -m unittest.
  * Shell tests (spec/**/*_test.sh): bash.
Each runs on a copy of base with the PR's changed files under spec/ and its changed test files (the new tests and
their helpers, factories and support files), then on the head.
  * End-to-end tests (e2e/) never run here: they need a site with the old code, and production must not run a PR's
    code (review of AntWeb #427). A PR whose only test is an e2e test needs Brian's exemption until the gate can find
    a red run of it on staging with master's code (AntWeb's gate does; not built for AntCat yet).
A test red on both sides is "unjudged", listed, not evidence. Exit 0: not needed, exempt, or at least one test red
on base and green on head. Exit 1: none.
"""
import argparse
import fnmatch
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# TEST_FIRST_REPO: another checkout (tools/release/test_test_first.py runs the check on a small repository of its own)
ROOT = Path(os.environ.get("TEST_FIRST_REPO") or Path(__file__).resolve().parents[2])

# Not code: a PR that changes only these needs no test. Markdown counts as not code only at the top level and under
# docs/ and doc/ (the app reads some Markdown at run time: review of #1627).
# Gemfile.lock and yarn.lock alone: a library update (Dependabot), for which no test can fail first; the full suite
# still runs on it (Brian, 2026-12-06). The Gemfile and package.json are code.
NOT_CODE = ["docs/*", "doc/*", "release-notes/*", "spec/*", "e2e/*", "*.md", "*/README.md", "VERSION", ".gitignore",
            "LICENSE*", "Gemfile.lock", "yarn.lock"]
TOP_LEVEL_ONLY = {"*.md", "LICENSE*"}
CHECK_FILES = ["tools/release/test_first.py", ".github/workflows/test-first.yml"]   # what produces the Test first run
RSPEC = "spec/*_spec.rb"
SHELL = "spec/*_test.sh"
E2E = "e2e/test_*.py"
BRIAN_LOGIN = "bpescador"   # Brian Fisher's GitHub account: the only one whose comment can exempt a PR
EXEMPT = re.compile(r"^\s*Test-first:\s*exempt\s+([0-9a-f]{7,40})\s*\((Brian \d{4}-\d{2}-\d{2}: .{8,})\)\s*$", re.M | re.I)
TIMEOUT = 1800


def git(*args, cwd=None):
    return subprocess.run(["git", *args], cwd=cwd or ROOT, capture_output=True, text=True, check=True).stdout


# ---- the plan (pure functions: tools/release/test_test_first.py) ----

def is_python_test(path):
    """tools/**/test_*.py (not this check's own test_first.py, which is code)."""
    return (path.startswith("tools/") and path.endswith(".py") and Path(path).name.startswith("test_")
            and path not in CHECK_FILES)


def needs_test(files):
    """The changed files that are code (not NOT_CODE, not a Python test under tools/)."""
    def not_code(f, p):
        return fnmatch.fnmatch(f, p) and not (p in TOP_LEVEL_ONLY and "/" in f)
    return [f for f in files if not is_python_test(f) and not any(not_code(f, p) for p in NOT_CODE)]


def exemption(text, head):
    """Brian's words from a "Test-first: exempt <sha> (Brian <date>: <words>)" line whose sha starts the head, or None."""
    for m in EXEMPT.finditer(text or ""):
        if head and head.lower().startswith(m.group(1).lower()):
            return m.group(2).strip()
    return None


def exemption_from_comments(comments, head):
    """Brian's words from the newest PR comment of BRIAN_LOGIN with an exemption line for the head, or None. Not the
    PR text: anyone who can edit it could add the line (review of AntWeb #427). Not an edited comment either: others
    with write access can edit a comment (review of #1643); a new comment is the way to change an exemption."""
    for c in reversed(comments or []):
        if c.get("updated_at") and c.get("updated_at") != c.get("created_at"):
            continue
        if (c.get("user") or {}).get("login") == BRIAN_LOGIN:
            words = exemption(c.get("body"), head)
            if words:
                return words
    return None


def tests_of(changed):
    """{kind: [paths]} of the test files added or changed (status A or M; a deleted test is no evidence)."""
    out = {"rspec": [], "python": [], "shell": [], "e2e": []}
    for status, path in changed:
        if status[:1] not in "AM":
            continue
        if fnmatch.fnmatch(path, RSPEC):
            out["rspec"].append(path)
        elif fnmatch.fnmatch(path, SHELL):
            out["shell"].append(path)
        elif fnmatch.fnmatch(path, E2E):
            out["e2e"].append(path)
        elif is_python_test(path):
            out["python"].append(path)
    return out


SETUP_FAILED = "setup failed"   # rspec_side: the side's bundle, yarn, schema or assets failed


def rspec_sides(run_json, files):
    """{file: "green" | "red" | "unjudged"} from one rspec JSON report, pending examples ignored. Red when an example
    of the file ran and failed; green when all that ran passed. A file that did not load or ran no example, a run that did not start
    (None) and a side that could not be set up (SETUP_FAILED) are unjudged: they say nothing about the change (review
    of #1643: a spec support file using what only the head has would make every spec red on base)."""
    if run_json == SETUP_FAILED or not run_json:
        return {f: "unjudged" for f in files}
    by_file = {}
    for ex in run_json.get("examples") or []:
        path = (ex.get("file_path") or "").removeprefix("./")
        by_file.setdefault(path, []).append(ex.get("status"))
    not_loaded = {f for f in files for msg in run_json.get("messages") or [] if f"loading ./{f}" in msg or f"loading {f}" in msg}
    out = {}
    for f in files:
        statuses = [st for st in by_file.get(f) or [] if st != "pending"]   # skip/xit/pending: ignored
        if f in not_loaded or not statuses:
            out[f] = "unjudged"
        else:
            out[f] = "green" if all(st == "passed" for st in statuses) else "red"
    return out


def verdict(results, code_files, exempt):
    """("not-needed" | "exempt" | "pass" | "fail", reason) from the per-test results."""
    if not code_files:
        return "not-needed", "no code changed"
    if exempt:
        return "exempt", exempt
    proof = [r for r in results if r["base"] == "red" and r["head"] == "green"]
    if proof:
        return "pass", ", ".join(r["id"] for r in proof[:6]) + (" and more" if len(proof) > 6 else "")
    if not results:
        return "fail", "the PR changes code but adds or changes no test this job runs (e2e tests: Brian's exemption)"
    return "fail", "no added or changed test failed on the code before the change"


# ---- running ----

def run(cmd, cwd, env=None, timeout=TIMEOUT):
    try:
        p = subprocess.run(cmd, cwd=cwd, env={**os.environ, **(env or {})}, capture_output=True, text=True,
                           timeout=timeout)
        return p.returncode, (p.stdout + p.stderr)[-4000:]
    except subprocess.TimeoutExpired:
        return 124, "timed out"


def result(kind, ident, base, head, base_log="", head_log=""):
    """base, head: "green", "red" or "unjudged" (did not load, ran nothing, or the side could not be set up)."""
    r = {"kind": kind, "id": ident, "base": base, "head": head}
    if base == "red" and head == "red":
        r["note"] = "unjudged: fails on head too"
        r["head_log"] = head_log[-800:]
    if "unjudged" in (base, head):
        r["note"] = "unjudged: did not load, ran no example or the setup failed on a side, see its log"
        r["head_log"] = head_log[-800:]
    if base != "green":
        r["base_log"] = base_log[-800:]
    return r


def base_tree(base, head, files, deleted=()):
    """A detached worktree at base with head's copies of the given files (the new tests and their helpers), and
    without the spec files the PR deletes (a deleted helper left behind could make a test red on base for the wrong
    reason: review of #1643)."""
    d = Path(tempfile.mkdtemp(prefix="testfirst-base-"))
    git("worktree", "add", "--detach", "-q", str(d), base)
    for path in deleted:
        (d / path).unlink(missing_ok=True)
    for path in files:
        dst = d / path
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(subprocess.run(["git", "show", f"{head}:{path}"], cwd=ROOT, capture_output=True,
                                       check=True).stdout)
    return d


def remove_tree(d):
    subprocess.run(["git", "worktree", "remove", "--force", str(d)], cwd=ROOT, capture_output=True)
    shutil.rmtree(d, ignore_errors=True)


def python_command(path):
    """A file with a __main__ block runs as a script; otherwise under unittest (a file that only defines test
    classes would exit 0 as a script on both sides: review of AntWeb #427)."""
    source = path.read_text(encoding="utf-8", errors="replace")
    if re.search(r"^if __name__ == .__main__.:", source, re.M):
        return [sys.executable, str(path)]
    return [sys.executable, "-m", "unittest", str(path)]


def simple_results(kind, files, base_root, head_root):
    out = []
    for f in files:
        sides = []
        for root in (base_root, head_root):
            cmd = python_command(Path(root) / f) if kind == "python" else ["bash", f]
            code, log = run(cmd, root)
            sides.append(("green" if code == 0 else "red", log))
        out.append(result(kind, f, sides[0][0], sides[1][0], sides[0][1], sides[1][1]))
    return out


# One side's test setup and run (CI: the Test first workflow). The database and Solr are the job's services; each side
# loads its own schema into the test database first.
RSPEC_SETUP = [
    ["cp", "config/database.github-actions.yml", "config/database.yml"],
    ["cp", "config/server.yml.example", "config/server.yml"],
    ["bundle", "install", "--quiet"],
    ["./bin/yarn", "install", "--frozen-lockfile", "--silent"],
    ["bundle", "exec", "rails", "db:drop", "db:create", "db:schema:load"],
    ["./bin/rails", "test:prepare"],
]


def rspec_side(tree, files):
    """(json or None, log) of one rspec run of the files in a tree, after its setup."""
    env = {"RAILS_ENV": "test", "NODE_ENV": "test", "DISABLE_DATABASE_ENVIRONMENT_CHECK": "1"}
    for cmd in RSPEC_SETUP:
        code, log = run(cmd, tree, env)
        if code != 0:
            return SETUP_FAILED, f"setup failed: {' '.join(cmd)}\n{log}"
    out = Path(tempfile.mkdtemp(prefix="testfirst-rspec-")) / "rspec.json"
    code, log = run(["bundle", "exec", "rspec", *files, "--format", "progress", "--format", "json", "--out", str(out)],
                    tree, env)
    try:
        return json.loads(out.read_text()), log
    except (OSError, ValueError):
        return None, log


def rspec_results(files, base_root, head_root):
    bjson, blog = rspec_side(base_root, files)
    hjson, hlog = rspec_side(head_root, files)
    b, h = rspec_sides(bjson, files), rspec_sides(hjson, files)
    return [result("rspec", f, b[f], h[f], blog, hlog) for f in files]


def changed_files(base, head):
    rows = [l.split("\t") for l in git("diff", "--name-status", "--no-renames", base, head).splitlines() if l.strip()]
    return [(r[0], r[-1]) for r in rows]


def report(res):
    lines = [f"Test first: {res['verdict'].upper()} - {res['reason']}"]
    if res["code_files"]:
        lines.append(f"  code changed: {len(res['code_files'])} files ({', '.join(res['code_files'][:5])}"
                     f"{' ...' if len(res['code_files']) > 5 else ''})")
    for r in res["results"]:
        lines.append(f"  {r['kind']:6} {r['id']}: base {r['base']}, head {r['head']}"
                     + (f"  ({r['note']})" if r.get("note") else ""))
    if res["tests"].get("e2e"):
        lines.append(f"  e2e tests not run here: {', '.join(res['tests']['e2e'])}")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("action", choices=["plan", "run"])
    ap.add_argument("--base", required=True, help="where the PR leaves master (git merge-base origin/master HEAD)")
    ap.add_argument("--head", default="HEAD")
    ap.add_argument("--exempt-file", help="the PR's comments, as JSON (gh api .../issues/N/comments); for runs by "
                    "hand only: the Test first workflow passes none, the gate reads Brian's comment itself")
    ap.add_argument("--json", type=Path)
    ap.add_argument("--rspec", action="store_true", help="run changed specs (needs the CI test setup: MySQL, Solr, "
                                                          "Ruby, Node, Chrome)")
    args = ap.parse_args(argv)

    head = git("rev-parse", args.head).strip()
    base = git("rev-parse", args.base).strip()
    changed = changed_files(base, head)
    code = needs_test([p for _, p in changed])
    comments = json.loads(Path(args.exempt_file).read_text() or "[]") if args.exempt_file else []
    exempt = exemption_from_comments(comments, head)
    tests = tests_of(changed)
    results = []
    if args.action == "run" and code and not exempt:
        support = [p for s, p in changed if s[:1] in "AM" and (p.startswith("spec/") or is_python_test(p))]
        deleted = [p for s, p in changed if s[:1] == "D" and p.startswith("spec/")]
        tree = base_tree(base, head, support, deleted)
        try:
            results += simple_results("python", tests["python"], tree, ROOT)
            results += simple_results("shell", tests["shell"], tree, ROOT)
            if args.rspec and tests["rspec"]:
                results += rspec_results(tests["rspec"], tree, ROOT)
        finally:
            remove_tree(tree)
    v, reason = verdict(results, code, exempt) if args.action == "run" else ("plan", f"tests: {tests}")
    res = {"base": base, "head": head, "code_files": code, "exempt": exempt, "tests": tests, "results": results,
           "verdict": v, "reason": reason}
    print(report(res))
    if args.json:
        args.json.write_text(json.dumps(res, indent=1))
    return 0 if v in ("pass", "exempt", "not-needed", "plan") else 1


if __name__ == "__main__":
    sys.exit(main())
