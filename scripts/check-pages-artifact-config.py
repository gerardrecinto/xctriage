#!/usr/bin/env python3
"""Keep Pages artifact upload and deployment scoped to the current run attempt."""

from pathlib import Path
import re
import sys


workflow = Path(".github/workflows/pages.yml").read_text()
checks = {
    "upload": r"uses: actions/upload-pages-artifact@[^\n]*\n\s+with:\n\s+name: github-pages-\$\{\{\s*github\.run_attempt\s*\}\}",
    "deploy": r"uses: actions/deploy-pages@[^\n]*\n\s+with:\n\s+artifact_name: github-pages-\$\{\{\s*github\.run_attempt\s*\}\}",
}

for action, pattern in checks.items():
    if re.search(pattern, workflow) is None:
        sys.exit(f"Pages {action} artifact must include github.run_attempt")

print("Pages upload and deploy use the current run attempt")
