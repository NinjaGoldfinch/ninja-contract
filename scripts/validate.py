"""Validate every example against its schema. Exits non-zero on any failure."""
import json
import sys
from pathlib import Path

from jsonschema import Draft202012Validator, FormatChecker

ROOT = Path(__file__).resolve().parent.parent
PAIRS = [
    ("schema/event.v1.json", "examples/events"),
    ("schema/stats.v1.json", "examples/stats"),
]


def main() -> int:
    failures = 0
    checked = 0
    for schema_path, examples_dir in PAIRS:
        schema = json.loads((ROOT / schema_path).read_text())
        Draft202012Validator.check_schema(schema)
        validator = Draft202012Validator(schema, format_checker=FormatChecker())
        for example in sorted((ROOT / examples_dir).glob("*.json")):
            checked += 1
            errors = list(validator.iter_errors(json.loads(example.read_text())))
            rel = example.relative_to(ROOT)
            if errors:
                failures += 1
                for err in errors:
                    where = "/".join(str(p) for p in err.absolute_path) or "(root)"
                    print(f"FAIL {rel}: {where}: {err.message}")
            else:
                print(f"ok   {rel}")
    print(f"{checked} checked, {failures} failed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
