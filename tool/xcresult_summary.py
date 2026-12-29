"""Prints pass/fail from `xcresulttool get test-results summary` JSON on stdin."""
import json
import sys

d = json.load(sys.stdin)
print(f"RESULT: {d['result']}  passed={d['passedTests']} failed={d['failedTests']}")
for f in d.get("testFailures", []):
    print("  -", f.get("failureText", ""))
sys.exit(0 if d["result"] == "Passed" else 1)
