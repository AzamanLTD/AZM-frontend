import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tool.ci import flutter_coverage as runner


class CoverageTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.output = Path(folder.name) / "lcov.info"

    def test_redirected_windows_report_preserves_both_markers(self):
        pipe = io.BytesIO()
        with io.TextIOWrapper(pipe, encoding="cp1252") as report:
            runner.configure_report(report)
            line = "\u2705 passed \u274c failed"
            print(line, file=report, flush=True)
            self.assertEqual(pipe.getvalue().decode("utf-8").strip(), line)

    def test_complete_batches(self):
        files = [f"{n}_test.dart" for n in range(161)]
        seen = []

        def collect(batch, output):
            seen.extend(batch)
            output.write_text("SF:file\nend_of_record\n")
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect):
            runner.run(files, self.output)
        self.assertEqual(seen, files)
        self.assertEqual(self.output.read_text().count("end_of_record"), 6)

    def test_full_shard_is_bounded_and_each_file_is_included_once(self):
        files = [f"test/{i}_test.dart" for i in range(343)]
        seen = []

        def collect(batch, report):
            self.assertLessEqual(len(batch), 32)
            seen.extend(batch)
            report.write_text("SF:file\nend_of_record\n")
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect):
            runner.run(files, self.output)
        self.assertEqual(seen, files)
        self.assertEqual(self.output.read_text().count("end_of_record"), 11)

    def test_isolated_file_retains_tests_and_coverage(self):
        files = ["first", "test/labs/settings_labs_entry_test.dart", "last"]
        def collect(batch, report):
            report.write_text("\n".join(batch))
            return "passed"
        with patch.object(runner, "attempt", side_effect=collect) as attempt:
            runner.run(files, self.output)
        self.assertEqual(attempt.call_count, 2)
        self.assertCountEqual(self.output.read_text().splitlines(), files)

    def test_each_full_app_file_gets_its_own_report(self):
        labs = "test/labs/settings_labs_entry_test.dart"
        router = "test/launch/launch_router_test.dart"
        audit = "test/layout/nav_band_clearance_audit_test.dart"
        files = ["first", labs, "middle", router, "last", audit]
        seen = []

        def collect(batch, report):
            seen.append(batch)
            report.write_text("\n".join(batch))
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect):
            runner.run(files, self.output)
        self.assertEqual(seen, [[labs], [router], [audit], ["first", "middle", "last"]])
        self.assertCountEqual(self.output.read_text().splitlines(), files)

    def test_linux_shutdown_suites_run_separately_without_losing_neighbors(self):
        isolated = [
            "test/friend_device_test.dart",
            "test/goldens/chat/ticket_detail_goldens_test.dart",
            "test/hotel_room_type_quote_test.dart",
        ]
        files = ["before", isolated[0], "between", *isolated[1:], "after"]
        seen = []

        def collect(batch, report):
            seen.append(batch)
            report.write_text("\n".join(batch))
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect):
            runner.run(files, self.output)
        self.assertEqual(seen, [[path] for path in isolated] + [["before", "between", "after"]])
        self.assertCountEqual(self.output.read_text().splitlines(), files)

    def test_failure_is_not_retried_and_stale_report_is_removed(self):
        self.output.write_text("old")
        with patch.object(runner, "attempt", return_value="failed") as attempt:
            with self.assertRaises(SystemExit):
                runner.run(["a"], self.output)
        self.assertEqual(attempt.call_count, 1)
        self.assertFalse(self.output.exists())

    def test_native_teardown_retries_entire_batch_once(self):
        with patch.object(runner, "attempt", return_value="teardown") as attempt, patch("builtins.print"):
            with self.assertRaises(SystemExit):
                runner.run(["a", "b"], self.output)
        self.assertEqual(attempt.call_count, 2)
        self.assertEqual(attempt.call_args_list[0], attempt.call_args_list[1])
        self.assertFalse(self.output.exists())

    def test_isolated_retry_includes_all_files_and_discards_partial_coverage(self):
        files = ["first", "second", "last"]
        seen = []

        def collect(batch, report):
            seen.append(batch)
            if len(seen) == 1:
                report.write_text("partial")
                return ("teardown", "second")
            report.write_text("\n".join(batch))
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect), patch("builtins.print"):
            runner.run(files, self.output)
        self.assertEqual(seen, [files, ["second"], ["first", "last"]])
        self.assertCountEqual(self.output.read_text().splitlines(), files)

    def test_distinct_shutdown_crashes_keep_each_successful_report_once(self):
        seen = []

        def collect(batch, report):
            seen.append(batch)
            self.assertFalse(report.exists())
            if len(seen) in (1, 3):
                report.write_text("partial")
                return ("teardown", batch[-1])
            report.write_text("\n".join(batch))
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect), patch("builtins.print"):
            runner.run(["a", "b", "c"], self.output)
        self.assertEqual(seen, [["a", "b", "c"], ["c"], ["a", "b"], ["b"], ["a"]])
        self.assertCountEqual(self.output.read_text().splitlines(), ["a", "b", "c"])

    def test_late_native_failure_replays_in_shorter_processes_without_losing_coverage(self):
        files = [str(i) for i in range(32)]
        seen = []

        def collect(batch, report):
            seen.append(batch)
            self.assertFalse(report.exists())
            if len(batch) > 20:
                report.write_text("partial")
                return ("teardown", batch[19])
            report.write_text("\n".join(batch))
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect), patch("builtins.print"):
            runner.run(files, self.output)
        self.assertEqual(seen[:2], [files, ["19"]])
        self.assertEqual([len(group) for group in seen[2:]], [12, 12, 7])
        self.assertCountEqual(self.output.read_text().splitlines(), files)

    def test_crashes_in_sibling_chunks_share_a_limit_and_discard_all_reports(self):
        files = [str(i) for i in range(32)]
        seen = []

        def collect(batch, report):
            seen.append(batch)
            report.write_text("\n".join(batch))
            if len(batch) >= 12:
                return ("teardown", batch[0])
            return "passed"

        with patch.object(runner, "attempt", side_effect=collect), patch("builtins.print"):
            with self.assertRaisesRegex(SystemExit, "Too many native teardown failures"):
                runner.run(files, self.output)
        self.assertEqual([len(group) for group in seen], [32, 1, 12, 1, 11, 12])
        self.assertFalse(self.output.exists())

    def test_repeated_crash_third_crash_and_real_failures_stop_collection(self):
        first = ("teardown", "a")
        second = ("teardown", "b")
        for outcomes in ([first, first], [first, "passed", "failed"],
                         [first, "passed", second, "failed"],
                         [first, "passed", second, "passed", ("teardown", "c")]):
            with self.subTest(outcomes=outcomes), patch.object(
                    runner, "attempt", side_effect=outcomes) as attempt, patch("builtins.print"):
                with self.assertRaises(SystemExit):
                    runner.run(["a", "b", "c"], self.output)
                self.assertEqual(attempt.call_count, len(outcomes))
                self.assertFalse(self.output.exists())

    def test_assertion_on_isolated_retry_fails_the_entire_run(self):
        with patch.object(runner, "attempt", side_effect=[("teardown", "a"), "failed"]) as attempt, patch("builtins.print"):
            with self.assertRaises(SystemExit):
                runner.run(["a", "b"], self.output)
        self.assertEqual(attempt.call_count, 2)
        self.assertFalse(self.output.exists())

    def test_only_native_failure_after_completion_can_trigger_restart(self):
        crash = "Shell subprocess crashed with segmentation fault."
        teardown = "❌ loading test/a_test.dart (failed after test completion)"
        for lines, expected in [
            ([crash, teardown], ("teardown", "test/a_test.dart")), ([crash], "failed"),
            ([teardown], "failed"), (["❌ actual assertion", crash, teardown], "failed"),
            ([], "failed"),  # Missing coverage even with a zero exit code.
        ]:
            with self.subTest(lines=lines), patch.object(runner.subprocess, "Popen") as spawn, \
                    patch.object(runner.os, "killpg", create=True) as kill, \
                    patch.object(runner.signal, "SIGKILL", 9, create=True), patch("builtins.print"):
                child = spawn.return_value.__enter__.return_value
                child.stdout = lines
                child.wait.return_value = 0
                self.assertEqual(runner.attempt(["test/a_test.dart"], self.output), expected)
                self.assertEqual(kill.called or child.kill.called, isinstance(expected, tuple))
