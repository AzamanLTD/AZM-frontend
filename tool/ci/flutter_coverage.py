"""Run Linux coverage in complete batches. Only retry a native teardown crash."""

from pathlib import Path
import os
import shutil
import signal
import subprocess
import sys
import tempfile


# Several Linux tester processes crashed during coverage collection after
# 58-74 suites in one invocation. Keep the lifetime well below that range.
BATCH_SIZE = 32


def configure_report(stream):
    # Flutter's GitHub reporter emits Unicode for successes and failures.
    # Windows pipes can default to a code page that cannot print either.
    if hasattr(stream, "reconfigure"):
        stream.reconfigure(encoding="utf-8", errors="backslashreplace")


def attempt(files, report):
    cmd = [shutil.which("flutter") or "flutter", "test", "--no-pub", "--coverage", "--concurrency=1",
           "--coverage-path=" + str(report), "--reporter=github", *files]
    saw_segfault = False
    other_failure = False
    crashed_file = None
    with subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace", start_new_session=True) as proc:
        for line in proc.stdout:
            print(line, end="", flush=True)
            if "Shell subprocess crashed with segmentation fault." in line:
                saw_segfault = True
            if "❌" in line:
                teardown = "loading " in line and "(failed after test completion)" in line
                if teardown and saw_segfault and not other_failure:
                    # Restrict the failing file to a member of this batch.
                    # Never treat log output as a new path or command.
                    normal = line.replace("\\", "/")
                    crashed_file = next((path for path in files
                                         if f"/{path} (failed after test completion)" in normal
                                         or f"loading {path} (failed after test completion)" in normal), None)
                    # Flutter can wait forever for coverage from the dead tester.
                    # The child has a dedicated process group, separate from CI.
                    try:
                        if os.name == 'nt':
                            proc.kill()
                        else:
                            os.killpg(proc.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    return ("teardown", crashed_file) if crashed_file else "teardown"
                other_failure = True
        if proc.wait() or saw_segfault or other_failure:
            return "failed"
    return "passed" if report.is_file() and report.stat().st_size else "failed"


def run(files, output):
    if not files or len(files) != len(set(files)):
        raise SystemExit("Expected a nonempty list of distinct suites")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as folder:
        reports = []
        # These suites hit Linux engine shutdown failures during
        # coverage collection. Give each a fresh tester and retain its LCOV.
        isolated = {
            "test/labs/settings_labs_entry_test.dart",
            "test/launch/launch_router_test.dart",
            "test/layout/nav_band_clearance_audit_test.dart",
            "test/friend_device_test.dart",
            "test/goldens/chat/ticket_detail_goldens_test.dart",
            "test/hotel_room_type_quote_test.dart",
        }
        batches = [[path] for path in files if path in isolated]
        remaining = [path for path in files if path not in isolated]
        batches.extend(remaining[i:i + BATCH_SIZE] for i in range(0, len(remaining), BATCH_SIZE))
        for start, batch in enumerate(batches):
            report = Path(folder) / f"{start}.info"
            outcome = attempt(batch, report)
            if isinstance(outcome, tuple) and outcome[0] == "teardown":
                # A second distinct suite can crash on shutdown in the remainder.
                # Each isolated retry must pass. Never retry a test failure.
                for index in range(2):
                    failed = outcome[1]
                    if failed not in batch:
                        raise SystemExit("Unknown suite in native teardown report")
                    print(f"::warning::Native tester failed after completion. Isolating {failed} and repeating the remaining suites.")
                    report.unlink(missing_ok=True)
                    retry = Path(folder) / f"{start}-isolated-{index}.info"
                    if attempt([failed], retry) != "passed":
                        raise SystemExit("Flutter tests or coverage collection failed on retry")
                    reports.append(retry)
                    batch = [path for path in batch if path != failed]
                    if not batch:
                        break
                    outcome = attempt(batch, report)
                    if outcome == "passed":
                        reports.append(report)
                        break
                    if not isinstance(outcome, tuple) or outcome[0] != "teardown":
                        raise SystemExit("Flutter tests or coverage collection failed on retry")
                else:
                    raise SystemExit("Too many native teardown failures in one batch")
                continue
            if outcome == "teardown":
                print("::warning::Native tester failed after completion. Repeating this complete coverage batch once.")
                report.unlink(missing_ok=True)
                outcome = attempt(batch, report)
            if outcome != "passed":
                raise SystemExit("Flutter tests or coverage collection failed")
            reports.append(report)
        # LCOV is a sequence of source records. Retain each complete record.
        with output.open("wb") as combined:
            for report in reports:
                combined.write(report.read_bytes().rstrip() + b"\n")


if __name__ == "__main__":
    configure_report(sys.stdout)
    run(Path(sys.argv[1]).read_text().splitlines(), Path("coverage/lcov.info"))
