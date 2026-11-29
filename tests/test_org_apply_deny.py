"""The shared deny floor's org-apply rules, matched against example commands.

exxo-infra's org stacks are applied by the "Apply (org)" workflow (pulumi-up-org.yml), which
only Tim may dispatch by hand in the GitHub UI. Same matcher model as
test_attended_ask_rules.py: `*` matches any text, spaces included; deny is checked before
allow; one simple command per example.

Known limits (not matchable by command text): dispatch by numeric workflow id
(`gh api .../actions/workflows/<id>/dispatches`, `gh workflow run <id>`), and `gh run rerun`,
which takes a run id with no workflow name in the command.

Usage: python3 -I tests/test_org_apply_deny.py
"""
import json
import os
import re
import unittest

C = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "files", "claude")


def load(name):
    with open(os.path.join(C, name)) as f:
        return json.load(f)["permissions"]


SHARED = load("settings.shared.json")
ATTENDED = load("settings.attended.json")


def patterns(perms, key):
    return [r[5:-1] for r in perms.get(key, []) if r.startswith("Bash(") and r.endswith(")")]


def matches(pattern, cmd):
    if pattern.endswith(":*"):
        pattern = pattern[:-2] + " *"
    rx = ".*".join(map(re.escape, pattern.split("*")))
    return bool(re.fullmatch(rx, cmd, re.S))


def decision(cmd):
    if any(matches(p, cmd) for p in patterns(SHARED, "deny")):
        return "deny"
    allows = patterns(SHARED, "allow") + patterns(ATTENDED, "allow")
    return "allow" if any(matches(p, cmd) for p in allows) else None


class OrgApplyDeny(unittest.TestCase):
    def assertDecision(self, want, cmds):
        for cmd in cmds:
            self.assertEqual(decision(cmd), want, cmd)

    def test_workflow_run_by_file_name_denied(self):
        self.assertDecision("deny", [
            "gh workflow run pulumi-up-org.yml",
            "gh workflow run pulumi-up-org.yml --ref main",
            "gh workflow run pulumi-up-org.yml -R Exxo-Labs/exxo-infra",
            "gh workflow run -R Exxo-Labs/exxo-infra pulumi-up-org.yml",
            "gh workflow run --repo Exxo-Labs/exxo-infra pulumi-up-org.yml",
            "gh -R Exxo-Labs/exxo-infra workflow run pulumi-up-org.yml",
            "gh workflow run .github/workflows/pulumi-up-org.yml",
        ])

    def test_workflow_run_by_display_name_denied(self):
        self.assertDecision("deny", [
            'gh workflow run "Apply (org)"',
            "gh workflow run 'Apply (org)' --ref main",
            'gh -R Exxo-Labs/exxo-infra workflow run "Apply (org)"',
            'gh workflow run "Apply (org)" --repo Exxo-Labs/exxo-infra',
        ])

    def test_api_dispatch_denied(self):
        self.assertDecision("deny", [
            "gh api repos/Exxo-Labs/exxo-infra/actions/workflows/pulumi-up-org.yml/dispatches -f ref=main",
            "gh api -X POST repos/Exxo-Labs/exxo-infra/actions/workflows/pulumi-up-org.yml/dispatches",
            "curl -X POST -H 'Accept: application/vnd.github+json' "
            "https://api.github.com/repos/Exxo-Labs/exxo-infra/actions/workflows/pulumi-up-org.yml/dispatches -d '{\"ref\":\"main\"}'",
        ])

    def test_reading_runs_stays_allowed(self):
        self.assertDecision("allow", [
            "gh run list --workflow pulumi-up-org.yml",
            "gh run list -R Exxo-Labs/exxo-infra --workflow pulumi-up-org.yml --limit 5",
            'gh run list --workflow "Apply (org)"',
            "gh run view 123456789",
            "gh run view 123456789 --log",
        ])

    def test_other_workflows_not_denied(self):
        self.assertNotEqual(decision("gh workflow run ci.yml"), "deny")
        self.assertNotEqual(decision("gh workflow run pulumi-up.yml --ref main"), "deny")
        self.assertNotEqual(
            decision("gh api repos/Exxo-Labs/exxo-infra/actions/workflows/ci.yml/dispatches -f ref=main"), "deny")

    def test_rules_present_in_shared_deny(self):
        for r in ("Bash(*workflow run*pulumi-up-org.yml*)", "Bash(*workflow run*Apply (org)*)",
                  "Bash(*pulumi-up-org.yml/dispatches*)"):
            self.assertIn(r, SHARED["deny"])


if __name__ == "__main__":
    unittest.main()
