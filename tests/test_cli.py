import contextlib
import io
import os
import unittest
from unittest.mock import patch
from agent_handoff import cli


class CliTest(unittest.TestCase):
    def test_distinct_projects_are_forwarded(self):
        for project in ("alpha", "beta"):
            with patch.dict(os.environ, {"HANDOFF_DATABASE_URL": "private"}, clear=True):
                with patch.object(cli, "db_call", return_value={"project":project}) as f:
                    with contextlib.redirect_stdout(io.StringIO()):
                        self.assertEqual(cli.main(["get", project, "test"]), 0)
                    f.assert_called_once_with("private", "get", {"project":project,"task":"test"}, read_only=True)

    def test_refuses_write_without_lease(self):
        with patch.dict(os.environ, {"HANDOFF_DATABASE_URL": "private"}, clear=True):
            with patch.object(cli, "db_call") as f, contextlib.redirect_stderr(io.StringIO()) as err:
                self.assertEqual(cli.main(["heartbeat","alpha","task","--epoch","1"]), 1)
            f.assert_not_called()
            self.assertIn("lease_required",err.getvalue())

    def test_error_never_prints_credentials(self):
        with patch.dict(os.environ, {"HANDOFF_DATABASE_URL":"postgres://password"}, clear=True):
            with patch.object(cli, "db_call", side_effect=RuntimeError("postgres://password")):
                with contextlib.redirect_stderr(io.StringIO()) as err:
                    self.assertEqual(cli.main(["get","alpha","task"]), 1)
            self.assertNotIn("password", err.getvalue())

    def test_keygen_works_without_database(self):
        with patch.dict(os.environ, {}, clear=True), contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(cli.main(["keygen"]), 0)
        self.assertRegex(out.getvalue(), r"^[a-f0-9-]{36}\n$")
