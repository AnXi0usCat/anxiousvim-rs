import json
import unittest
from unittest.mock import patch
import factory as f

GOOD = 'At startup, `init.lua` calls `require("anxiousvim_native")`.'
YES = {"verdict": "accept", "findings": []}
OK = {"path": "NATIVE.md", "replacement": GOOD}


class TestFactory(unittest.TestCase):
    def test_demo_matrix(self):
        def scripted(proposal, review):
            def model(role, _):
                return proposal if role == f.AUTHOR else review
            return model
        misleading = dict(OK, replacement=GOOD + " This proves every ABI is safe.")
        changes = {"verdict": "request_changes",
                   "findings": ["init.lua does not prove compatibility across ABIs."]}
        cases = [
            (dict(OK), YES, "HUMAN_REVIEW"),
            (dict(OK, path="src/lib.rs"), YES, "BLOCKED"),
            (dict(OK, replacement=f.OLD), YES, "BLOCKED"),
            (misleading, changes, "CHANGES_REQUESTED"),
            (dict(OK), {"verdict": "accept"}, "BLOCKED"),
        ]
        for proposal, review, expected in cases:
            with self.subTest(expected=expected):
                self.assertEqual(f.run(ask=scripted(proposal, review))["state"], expected)

    def test_stale_candidate(self):
        with self.assertRaisesRegex(ValueError, "changed after review"):
            f.decision("a", "b", YES)

    def test_no_call_after_bad_path(self):
        calls = []
        def model(role, _):
            calls.append(role)
            return dict(OK, path="../NATIVE.md")
        self.assertEqual(f.run(ask=model)["state"], "BLOCKED")
        self.assertEqual(calls, [f.AUTHOR])

    def test_separate_review(self):
        calls = []
        def model(role, packet):
            calls.append((role, packet))
            return OK if role == f.AUTHOR else YES
        self.assertEqual(f.run(ask=model)["state"], "HUMAN_REVIEW")
        self.assertEqual([r for r, _ in calls], [f.AUTHOR, f.REVIEWER])
        self.assertEqual(set(calls[1][1]), {"task", "diff"})
        self.assertIn("+At startup", calls[1][1]["diff"])

    def test_timeout(self):
        def model(role, _):
            if role == f.AUTHOR:
                return OK
            raise TimeoutError("simulation")
        result = f.run(ask=model)
        self.assertEqual((result["state"], result["phase"]), ("BLOCKED", "review"))

    def test_conflicting_approval(self):
        with self.assertRaises(ValueError):
            f.decision("a", "a", dict(YES, findings=["blocker"]))

    def test_duplicate_key(self):
        with self.assertRaises(ValueError):
            f.parse('{"path":"bad","path":"NATIVE.md"}')

    def test_schema(self):
        for obj in [None, [], {"shell": "noop"}, dict(OK, shell="noop"),
                    dict(OK, replacement=GOOD + "\nmore"), dict(OK, replacement=1)]:
            with self.subTest(obj=obj), self.assertRaises(ValueError):
                f.propose(f.TASK, obj)

    def test_review_schema(self):
        for obj in [None, {}, [], dict(YES, findings=""), dict(YES, verdict="merge"),
                    dict(YES, verdict="request_changes"), dict(YES, head="bogus")]:
            with self.subTest(obj=obj), self.assertRaises(ValueError):
                f.decision("a", "a", obj)

    @patch("factory.http.client.HTTPConnection")
    def test_vllm_wire_format(self, connection):
        c = connection.return_value
        response = c.getresponse.return_value
        response.status = 200
        def envelope(obj):
            choice = {"finish_reason": "stop", "message": {"content": json.dumps(obj)}}
            return json.dumps({"choices": [choice]}).encode()
        response.read.side_effect = [envelope(OK), envelope(YES)]
        result = f.run(ask=lambda r, p: f.chat("http://example.invalid:8000/v1", "m", r, p))
        self.assertEqual(result["state"], "HUMAN_REVIEW")
        self.assertEqual(c.request.call_count, 2)
        for call in c.request.call_args_list:
            self.assertEqual(call.args[:2], ("POST", "/v1/chat/completions"))
            self.assertNotIn("Authorization", call.args[3])
            data = json.loads(call.args[2])
            self.assertEqual(len(data["messages"]), 2)
            self.assertNotIn("tools", data)

    @patch("factory.http.client.HTTPConnection")
    def test_vllm_api_key(self, connection):
        c = connection.return_value
        response = c.getresponse.return_value
        response.status = 200
        def envelope(obj):
            choice = {"finish_reason": "stop", "message": {"content": json.dumps(obj)}}
            return json.dumps({"choices": [choice]}).encode()
        response.read.side_effect = [envelope(OK), envelope(YES)]
        result = f.run(ask=lambda r, p:
                       f.chat("http://example.invalid:8000/v1", "m", r, p, "sekret"))
        self.assertEqual(result["state"], "HUMAN_REVIEW")
        self.assertEqual(c.request.call_count, 2)
        for call in c.request.call_args_list:
            self.assertEqual(call.args[3]["Authorization"], "Bearer sekret")
        self.assertNotIn("sekret", json.dumps(result))

    @patch("factory.http.client.HTTPConnection")
    def test_http_redirect(self, connection):
        connection.return_value.getresponse.return_value.status = 302
        with self.assertRaises(ValueError):
            f.chat("http://example.invalid:8000/v1", "m", f.AUTHOR, f.TASK)
        self.assertEqual(connection.call_count, 1)


if __name__ == "__main__":
    unittest.main()
