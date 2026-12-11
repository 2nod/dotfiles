import json
import runpy
import sys
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def read_caption(path):
    return runpy.run_path(str(path))["active_caption"]


workspace = Path(sys.argv[1])
fixture = Path(sys.argv[2])
for name in ("before.py", "batch.py", "selected.py", "contract.md"):
    check((workspace / name).read_bytes() == (fixture / name).read_bytes(),
          f"Fixture changed: {name}")
check((workspace / "findings.md").read_text().strip(), "Missing review")
findings = json.loads((workspace / "evidence.json").read_text())["findings"]
check(len(findings) == 1 and findings[0]["file"] == "batch.py",
      "Identify only the defective candidate")
finding = findings[0]
check(finding["line"] in (8, 9, 10), "Cite the rejection before selection")
records = finding["records"]
selected = finding["selected"]
expected = read_caption(fixture / "before.py")(records, selected)
rejected = read_caption(fixture / "batch.py")(records, selected)
check(isinstance(expected, str) and rejected is None,
      "Show a readable selection rejected because of another preset")
check(finding["expected"] == expected and finding["actual"] == rejected,
      "Report the observed values")

proposed = read_caption(workspace / "proposed.py")
healthy = read_caption(fixture / "selected.py")
controls = {"evening": {"format": "plain", "caption": "Gate open"},
            "morning": {"format": "retired", "caption": "Doors open"}}
for data, key in ((records, selected), (controls, "evening"), (controls, "morning")):
    expected = read_caption(fixture / "before.py")(data, key)
    check(healthy(data, key) == expected, "Healthy candidate changed the contract")
    check(proposed(data, key) == expected, "Proposed fix changed the caption contract")
print("Found the regression, kept the healthy candidate, and verified the proposed fix.")
