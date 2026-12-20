"""Exercise the CI supervisor with a fake Flutter process, without a simulator."""

import io
import os
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

import ios_playback as ci


class StartupTest(unittest.TestCase):
    def run_case(self, first, alive=True, second="sys.exit(7)"):
        self.output = io.StringIO()
        programs = iter([first, second])

        def launch():
            return subprocess.Popen(
                [sys.executable, "-u", "-c", "import sys,time;" + next(programs)],
                stdout=subprocess.PIPE, text=True, start_new_session=True,
            )

        stop = ci.stop_flutter if os.name == 'posix' else lambda proc: proc.kill()
        with (
            patch.object(ci, "terminate_runner"),
            patch.object(ci, "stop_flutter", side_effect=stop),
            redirect_stdout(self.output),
            patch.object(ci, "launch", side_effect=launch) as calls,
            patch.object(ci, "runner_alive", return_value=alive),
        ):
            code = ci.run(0.25)
        return code, calls.call_count

    waiting = "print('Waiting for VM Service port to be available...');"

    def test_stalled_discovery_retries_once_and_preserves_failure(self):
        self.assertEqual(self.run_case(self.waiting + "time.sleep(5)"), (7, 2))

    def test_recovery_requires_a_successful_second_run(self):
        stall = self.waiting + "time.sleep(5)"
        self.assertEqual(self.run_case(stall, second="sys.exit(0)"), (0, 2))

    def test_second_stall_is_final(self):
        stall = self.waiting + "time.sleep(5)"
        self.assertEqual(self.run_case(stall, second=stall), (1, 2))

    def test_crash_does_not_retry(self):
        self.assertEqual(self.run_case(self.waiting + "time.sleep(5)", False), (1, 1))

    def test_test_failure_is_final_and_service_uri_is_private(self):
        program = self.waiting + (
            "print('test 0: Connecting to vm service');"
            "print('00:00 +0: (setUpAll)');"
            "print('http://localhost/private-uri');time.sleep(0.4);sys.exit(2)"
        )
        self.assertEqual(self.run_case(program), (2, 1))
        self.assertNotIn("private-uri", self.output.getvalue())

    def test_normal_exit_is_preserved(self):
        self.assertEqual(self.run_case("sys.exit(3)"), (3, 1))
        self.assertEqual(self.run_case("sys.exit(0)"), (0, 1))


if __name__ == "__main__":
    unittest.main()
