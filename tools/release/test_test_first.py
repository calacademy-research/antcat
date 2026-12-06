"""Tests of the test-first check (tools/release/test_first.py; Brian Fisher, 2026-12-05): a pull request that changes
code needs a test that fails on the code before the change and passes after it. The rules, then the check end to end
on a small git repository of its own. Run: python3 -m unittest tools/release/test_test_first.py (also in CI)."""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TOOL = ROOT / "tools/release/test_first.py"


def load():
    spec = importlib.util.spec_from_file_location("test_first", TOOL)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tf = load()
HEAD = "9791f9fc22c0b8516e8ea3769bea3dab22f2cc3f"


class RulesTest(unittest.TestCase):
    def test_what_is_code(self):
        files = ["app/models/taxon.rb", "app/views/api_keys/confirm.html.haml", "config/routes.rb",
                 "app/assets/javascripts/all_pages/global.js", "db/migrate/20261205_x.rb", "Gemfile.lock",
                 "tools/release/gate.py", ".github/workflows/main.yml", "script/deploy", "tools/release/test_first.py",
                 "docs/data-flows.md", "doc/x.md", "release-notes/1.md", "spec/models/taxon_spec.rb",
                 "spec/support/capybara.rb", "e2e/test_api.py", "tools/release/test_gate.py",
                 "README.md", "VERSION", ".gitignore", "LICENSE"]
        self.assertEqual(["app/models/taxon.rb", "app/views/api_keys/confirm.html.haml", "config/routes.rb",
                          "app/assets/javascripts/all_pages/global.js", "db/migrate/20261205_x.rb", "Gemfile.lock",
                          "tools/release/gate.py", ".github/workflows/main.yml", "script/deploy",
                          "tools/release/test_first.py"],
                         tf.needs_test(files))
        self.assertEqual([], tf.needs_test(["docs/a.md", "spec/features/x_spec.rb", "VERSION"]))
        # Markdown is "not code" only at the top level and under docs/: the app serves some (review of #1627)
        self.assertEqual(["app/views/help/notes.md"], tf.needs_test(["app/views/help/notes.md", "CHANGES.md"]))
        # library updates that change only the lock files (Dependabot) need no test (Brian, 2026-12-06); the Gemfile
        # and package.json are code
        self.assertEqual([], tf.needs_test(["Gemfile.lock"]))
        self.assertEqual([], tf.needs_test(["yarn.lock"]))
        self.assertEqual(["Gemfile", "package.json"], tf.needs_test(["Gemfile", "Gemfile.lock", "package.json", "yarn.lock"]))
        self.assertEqual(["vendor/x/Gemfile.lock"], tf.needs_test(["vendor/x/Gemfile.lock"]))   # the top-level ones only
        # a README anywhere is documentation (tools/release/README.md, e2e/README.md)
        self.assertEqual([], tf.needs_test(["tools/release/README.md", "e2e/README.md"]))

    def test_which_tests_count(self):
        changed = [("A", "spec/features/api_keys/show_api_key_spec.rb"), ("M", "spec/models/taxon_spec.rb"),
                   ("D", "spec/models/gone_spec.rb"), ("M", "spec/support/capybara.rb"),
                   ("A", "tools/release/test_test_first.py"), ("M", "spec/script/deploy_test.sh"),
                   ("M", "e2e/test_api.py"), ("A", "app/models/y.rb")]
        self.assertEqual({"rspec": ["spec/features/api_keys/show_api_key_spec.rb", "spec/models/taxon_spec.rb"],
                          "python": ["tools/release/test_test_first.py"],
                          "shell": ["spec/script/deploy_test.sh"],
                          "e2e": ["e2e/test_api.py"]}, tf.tests_of(changed))

    def test_exemption_needs_brians_dated_words_and_the_head(self):
        """Review of AntWeb 9791f9f: an exemption names the commit it was given for, so a later push needs a new one."""
        line = "Test-first: exempt 9791f9f (Brian 2026-12-05: wording of a help box only)"
        self.assertEqual("Brian 2026-12-05: wording of a help box only", tf.exemption(f"Rollback: x\n{line}\n", HEAD))
        self.assertTrue(tf.exemption(f"Test-first: exempt {HEAD} (Brian 2026-12-05: wording of a help box only)", HEAD))
        for bad in ["Test-first: exempt 1234567 (Brian 2026-12-05: wording of a help box only)",   # another commit
                    "Test-first: exempt (Brian 2026-12-05: wording of a help box only)",           # no commit
                    "Test-first: exempt 9791f9 (Brian 2026-12-05: wording of a help box only)",    # under 7 characters
                    "Test-first: exempt 9791f9f (Claude 2026-12-05: trivial change here)",
                    "Test-first: exempt 9791f9f (Brian: no date given here)",
                    "Test-first: exempt 9791f9f (Brian 2026-12-05: ok)",                           # a few real words
                    "Test-first: exempt", None]:
            self.assertIsNone(tf.exemption(bad, HEAD), bad)

    def test_the_workflow_reads_no_comments(self):
        """Review of #1643: the PR's own code runs in the Test first job before the tool (Gemfile, yarn), so the job
        must not decide exemptions; the gate reads Brian's comment itself."""
        workflow = (ROOT / ".github/workflows/test-first.yml").read_text()
        self.assertNotIn("comments", workflow)
        self.assertNotIn("GH_TOKEN", workflow)

    def test_only_a_comment_from_brians_account_exempts(self):
        """Review of AntWeb #427: a line in the PR text could be added by anyone who can edit it."""
        line = "Test-first: exempt 9791f9f (Brian 2026-12-05: emergency fix, test follows tomorrow)"
        self.assertIsNone(tf.exemption_from_comments([{"user": {"login": "someone"}, "body": line}], HEAD))
        self.assertTrue(tf.exemption_from_comments([{"user": {"login": "bpescador"}, "body": line}], HEAD))
        self.assertIsNone(tf.exemption_from_comments([], HEAD))

    def test_an_edited_comment_does_not_exempt(self):
        """Review of #1643: others with write access can edit a comment; only one never edited counts."""
        line = "Test-first: exempt 9791f9f (Brian 2026-12-05: emergency fix, test follows tomorrow)"
        edited = {"user": {"login": "bpescador"}, "body": line,
                  "created_at": "2026-12-05T10:00:00Z", "updated_at": "2026-12-05T11:00:00Z"}
        self.assertIsNone(tf.exemption_from_comments([edited], HEAD))
        unedited = dict(edited, updated_at="2026-12-05T10:00:00Z")
        self.assertTrue(tf.exemption_from_comments([unedited], HEAD))

    def test_verdicts(self):
        red_green = {"kind": "rspec", "id": "a", "base": "red", "head": "green"}
        green_green = {"kind": "rspec", "id": "b", "base": "green", "head": "green"}
        both_red = {"kind": "rspec", "id": "c", "base": "red", "head": "red"}
        self.assertEqual("not-needed", tf.verdict([], [], None)[0])
        self.assertEqual("exempt", tf.verdict([], ["app/a.rb"], "Brian 2026-12-05: copy change only")[0])
        self.assertEqual("fail", tf.verdict([], ["app/a.rb"], None)[0])
        self.assertEqual("fail", tf.verdict([green_green], ["app/a.rb"], None)[0], "green on the old code proves nothing")
        self.assertEqual("fail", tf.verdict([both_red], ["app/a.rb"], None)[0], "unjudged is no evidence")
        self.assertEqual(("pass", "a"), tf.verdict([green_green, red_green], ["app/a.rb"], None))

    def test_rspec_result_by_file(self):
        """One rspec run per side; a file is red when an example in it ran and failed."""
        run = {"examples": [{"file_path": "./spec/a_spec.rb", "status": "passed"},
                            {"file_path": "./spec/b_spec.rb", "status": "failed"},
                            {"file_path": "./spec/b_spec.rb", "status": "passed"},
                            {"file_path": "./spec/d_spec.rb", "status": "pending"}],
               "messages": ["An error occurred while loading ./spec/c_spec.rb."]}
        files = ["spec/a_spec.rb", "spec/b_spec.rb", "spec/c_spec.rb", "spec/d_spec.rb", "spec/e_spec.rb"]
        # red only when examples ran and one failed or was pending; a file that did not load or ran no example is
        # unjudged (review of #1643: a support file using what only the head has would make every spec red on base)
        # pending examples are ignored (review of #1643): d_spec ran only a pending one, so it ran nothing judgeable
        self.assertEqual({"spec/a_spec.rb": "green", "spec/b_spec.rb": "red", "spec/c_spec.rb": "unjudged",
                          "spec/d_spec.rb": "unjudged", "spec/e_spec.rb": "unjudged"},
                         tf.rspec_sides(run, files))
        mixed = {"examples": [{"file_path": "./spec/a_spec.rb", "status": "pending"},
                              {"file_path": "./spec/a_spec.rb", "status": "passed"}]}
        self.assertEqual({"spec/a_spec.rb": "green"}, tf.rspec_sides(mixed, ["spec/a_spec.rb"]))
        # no JSON (the run did not start): unjudged
        self.assertEqual({"spec/a_spec.rb": "unjudged"}, tf.rspec_sides(None, ["spec/a_spec.rb"]))

    def test_a_side_whose_setup_failed_is_unjudged_not_red(self):
        """Review of #1643: a base whose bundle, yarn, schema or assets failed proves nothing about the new spec."""
        r = tf.result("rspec", "spec/a_spec.rb", "unjudged", "green", "setup failed: yarn")
        self.assertEqual("unjudged", r["base"])
        self.assertEqual("fail", tf.verdict([r], ["app/a.rb"], None)[0])
        self.assertEqual({"spec/a_spec.rb": "unjudged"}, tf.rspec_sides(tf.SETUP_FAILED, ["spec/a_spec.rb"]))


_TMP = tempfile.TemporaryDirectory(prefix="tf-tests-")


def make_repo():
    """A git repository with tools/add.py (a bug: subtracts) on master."""
    d = Path(tempfile.mkdtemp(prefix="tf-repo-", dir=_TMP.name))
    g = lambda *a: subprocess.run(["git", *a], cwd=d, check=True, capture_output=True)
    g("init", "-q", "-b", "master")
    g("config", "user.email", "t@example.org")
    g("config", "user.name", "t")
    (d / "tools").mkdir()
    (d / "tools/add.py").write_text("def add(a, b):\n    return a - b\n")
    (d / "tools/test_old.py").write_text("assert 1 == 1\n")
    g("add", ".")
    g("commit", "-qm", "base")
    return d, g


def check(repo, comments=None):
    env = {**os.environ, "TEST_FIRST_REPO": str(repo)}
    args = [sys.executable, str(TOOL), "run", "--base", "master", "--head", "HEAD"]
    if comments is not None:
        f = repo.parent / (repo.name + "-comments.json")
        f.write_text(json.dumps(comments))
        args += ["--exempt-file", str(f)]
    p = subprocess.run(args, env=env, capture_output=True, text=True, cwd=repo)
    return p.returncode, p.stdout + p.stderr


TEST_ADD = ("import sys, pathlib, unittest\nsys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))\n"
            "from add import add\n\nclass AddTest(unittest.TestCase):\n    def test_add(self):\n"
            "        self.assertEqual(5, add(2, 3))\n")


class EndToEndTest(unittest.TestCase):
    def test_a_fix_with_a_test_that_fails_first_passes(self):
        repo, g = make_repo()
        g("checkout", "-qb", "fix")
        (repo / "tools/add.py").write_text("def add(a, b):\n    return a + b\n")
        (repo / "tools/test_add.py").write_text(TEST_ADD)
        g("add", ".")
        g("commit", "-qm", "fix")
        code, out = check(repo)
        self.assertEqual(0, code, out)
        self.assertIn("tools/test_add.py: base red, head green", out)

    def test_a_test_that_passes_on_the_old_code_is_refused(self):
        repo, g = make_repo()
        g("checkout", "-qb", "fix")
        (repo / "tools/add.py").write_text("def add(a, b):\n    return a + b\n")
        (repo / "tools/test_weak.py").write_text("import unittest\n\nclass T(unittest.TestCase):\n"
                                                 "    def test_true(self):\n        self.assertTrue(True)\n")
        g("add", ".")
        g("commit", "-qm", "fix with a weak test")
        code, out = check(repo)
        self.assertEqual(1, code, out)
        self.assertIn("base green", out)

    def test_no_test_is_refused_unless_brian_exempts_the_head(self):
        repo, g = make_repo()
        g("checkout", "-qb", "fix")
        (repo / "tools/add.py").write_text("def add(a, b):\n    return a + b  # fixed\n")
        g("add", ".")
        g("commit", "-qm", "fix without a test")
        code, out = check(repo)
        self.assertEqual(1, code, out)
        self.assertIn("adds or changes no test", out)
        sha = subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, capture_output=True, text=True).stdout.strip()
        line = f"Test-first: exempt {sha[:9]} (Brian 2026-12-05: emergency fix, test follows tomorrow)\n"
        self.assertEqual(1, check(repo, [{"user": {"login": "someone"}, "body": line}])[0], "not Brian's account")
        code, out = check(repo, [{"user": {"login": "bpescador"}, "body": line}])
        self.assertEqual(0, code, out)
        self.assertIn("EXEMPT", out)

    def test_a_spec_file_the_pr_deletes_is_gone_from_the_base_copy(self):
        """Review of #1643: a spec helper the PR deletes, left in the base copy, could make a new test red on base
        for the wrong reason (and count as proof). Files under spec/ that the PR deletes are removed from the copy."""
        repo, g = make_repo()
        (repo / "spec/support").mkdir(parents=True)
        (repo / "spec/support/old_helper.sh").write_text("exit 1\n")
        g("add", ".")
        g("commit", "-qm", "an old spec helper")
        g("checkout", "-qb", "fix")
        g("rm", "-q", "spec/support/old_helper.sh")
        (repo / "tools/add.py").write_text("def add(a, b):\n    return a + b\n")
        (repo / "spec").mkdir(exist_ok=True)   # git rm removed the emptied directories
        (repo / "spec/helpers_test.sh").write_text("test ! -e spec/support/old_helper.sh\n")
        g("add", ".")
        g("commit", "-qm", "remove the old helper")
        code, out = check(repo)
        self.assertEqual(1, code, out)
        self.assertIn("spec/helpers_test.sh: base green, head green", out)

    def test_docs_only_needs_nothing(self):
        repo, g = make_repo()
        g("checkout", "-qb", "docs")
        (repo / "docs").mkdir()
        (repo / "docs/a.md").write_text("words\n")
        g("add", ".")
        g("commit", "-qm", "docs")
        code, out = check(repo)
        self.assertEqual(0, code, out)
        self.assertIn("NOT-NEEDED", out)


if __name__ == "__main__":
    unittest.main()
