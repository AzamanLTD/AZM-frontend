"""Exercise the mobile preflight using synthetic local files."""
import json
from pathlib import Path
import plistlib
import tempfile
import unittest

from check_release_inputs import problems


class ReleaseInputs(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        for path in ("android/app", "ios/Flutter", "ios/Runner"):
            (self.root / path).mkdir(parents=True)
        self.env = dict(ENV="prod", API_HOST="example.invalid",
                        GOOGLE_SERVER_CLIENT_ID="test.apps.googleusercontent.com")

    def test_missing_inputs_are_reported_together(self):
        self.assertEqual(len(list(problems(self.root, {}))), 7)

    def test_http_demo_and_malformed_host_are_refused(self):
        self.env.update(API_SCHEME="http", DEMO_MODE="true", API_HOST="user@host:123")
        self.assertEqual(len(list(problems(self.root, self.env))), 7)

    def test_matching_fixtures_and_wrong_project(self):
        (self.root / "android/key.properties").write_text("test")
        (self.root / "ios/Flutter/Owner.xcconfig").write_text("DEVELOPMENT_TEAM = TESTTEAM12")
        (self.root / "ios/Runner/GoogleService-Info.plist").write_bytes(plistlib.dumps(dict(
            PROJECT_ID="azaman-app", BUNDLE_ID="com.azaman.app", CLIENT_ID="test",
            REVERSED_CLIENT_ID="test.reverse")))
        client = dict(client_info=dict(android_client_info=dict(package_name="com.azaman.app")),
                      oauth_client=[dict(client_type=3, client_id=self.env["GOOGLE_SERVER_CLIENT_ID"])])
        for project, count in [("azaman-app", 0), ("other", 1)]:
            data = dict(project_info=dict(project_id=project), client=[client])
            (self.root / "android/app/google-services.json").write_text(json.dumps(data))
            issues = list(problems(self.root, self.env))
            self.assertEqual(len(issues), count, issues)


if __name__ == "__main__":
    unittest.main()
