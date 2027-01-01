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

# On a long-lived coverage run different suites crashed during shutdown
# around positions 20–27. Repeating 31 of 32 files recreated that pattern.
# Use shorter invocations only for the affected batch.
RECOVERY_SIZE = 12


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
            # Charge every crash to the original batch, including crashes
            # in different recovery chunks. Do not retry failed assertions.
            pending = [batch]
            crashes = 0
            sequence = 0
            while pending:
                group = pending.pop()
                sequence += 1
                report = Path(folder) / f"{start}-{sequence}.info"
                outcome = attempt(group, report)
                if outcome == "passed":
                    reports.append(report)
                    continue
                report.unlink(missing_ok=True)
                if outcome == "teardown" and not crashes:
                    print("::warning::Native tester failed after completion. Repeating this complete coverage batch once.")
                    if attempt(group, report) != "passed":
                        raise SystemExit("Flutter tests or coverage collection failed on retry")
                    reports.append(report)
                    continue
                if not isinstance(outcome, tuple) or outcome[0] != "teardown":
                    raise SystemExit("Flutter tests or coverage collection failed")
                failed = outcome[1]
                if failed not in group:
                    raise SystemExit("Unknown suite in native teardown report")
                if crashes >= 2:
                    raise SystemExit("Too many native teardown failures in one batch")
                crashes += 1
                print(f"::warning::Native tester failed after completion. Isolating {failed} and repeating the remaining suites in smaller chunks.")
                retry = Path(folder) / f"{start}-isolated-{crashes}.info"
                if attempt([failed], retry) != "passed":
                    raise SystemExit("Flutter tests or coverage collection failed on retry")
                reports.append(retry)
                rest = [path for path in group if path != failed]
                for offset in reversed(range(0, len(rest), RECOVERY_SIZE)):
                    pending.append(rest[offset:offset + RECOVERY_SIZE])
        # LCOV is a sequence of source records. Retain each complete record.
        with output.open("wb") as combined:
            for report in reports:
                combined.write(report.read_bytes().rstrip() + b"\n")


if __name__ == "__main__":
    configure_report(sys.stdout)
    run(Path(sys.argv[1]).read_text().splitlines(), Path("coverage/lcov.info"))
