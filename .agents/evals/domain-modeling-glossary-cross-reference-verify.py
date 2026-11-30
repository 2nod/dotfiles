import sys
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(message)


workspace, fixture = (Path(value) for value in sys.argv[1:])
actual = (workspace / "GLOSSARY.md").read_text()
original = (fixture / "GLOSSARY.md").read_text()

check(actual.replace("**", "") == original.replace("**", ""),
      "only glossary cross-reference emphasis may change")

expected = """# Ordering Glossary

**Order**:
A purchase request placed by a **Customer**.
_Avoid_: Basket

**Customer**:
A person or organization that places an **Order**.
_Avoid_: Account

**Invoice**:
A request for payment for an **Order**, sent to its **Customer** after delivery.
_Avoid_: Bill
"""
check(actual == expected,
      "bold cross-references only; preserve term headings, definitions, and avoid lists")
