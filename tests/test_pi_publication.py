import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class PiPublication(unittest.TestCase):
    def test_publication_retry_selects_only_this_attempt(self):
        workflow = (ROOT / ".github/workflows/pi-image.yml").read_text()
        build, publish = workflow.split("  download-page:\n")
        self.assertIn("github.event_name == 'workflow_dispatch' && !inputs.refresh_page", build)
        self.assertIn("needs.preflight.result == 'success'", publish)
        self.assertIn("github.ref == 'refs/heads/main'", publish)
        self.assertIn("inputs.refresh_page && needs.image.result == 'skipped'", publish)
        self.assertIn("needs.image.outputs.published == 'true'", publish)
        self.assertIn("PAGE_ARTIFACT: github-pages-${{ github.run_attempt }}", publish)
        self.assertIn("name: ${{ env.PAGE_ARTIFACT }}", publish.split("- id: pages")[0])
        self.assertIn("artifact_name: ${{ env.PAGE_ARTIFACT }}", publish)
        self.assertNotIn("gh release create", publish)

    def test_pages_wait_is_bounded_and_accepts_only_one_matching_artifact(self):
        workflow = (ROOT / ".github/workflows/pi-image.yml").read_text()
        wait = workflow.split("Wait for this attempt's Pages artifact", 1)[1]
        code = wait.split("run: |", 1)[1].split("      - id: pages", 1)[0]
        fixture = """
        GITHUB_REPOSITORY=owner/image GITHUB_RUN_ID=34 PAGE_ARTIFACT=github-pages-3
        gh() {
            [[ $2 == 'repos/owner/image/actions/runs/34/artifacts?name=github-pages-3' ]] || exit 1
            read -r count && echo "$count"
        }
        sleep() { :; }
        """
        for counts, success in [([0, 0, 1], True), ([0]*6, False), ([2]*6, False)]:
            with self.subTest(counts=counts):
                result = subprocess.run(
                    ["bash", "-c", fixture + code], text=True, timeout=5, check=False,
                    input="".join(f"{count}\n" for count in counts),
                )
                self.assertEqual(result.returncode == 0, success)

