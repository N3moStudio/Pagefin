"""Run with Python 3 to refresh the offline checklist after editing FEATURES.md."""
import base64
from collections import Counter
from html import escape
from pathlib import Path
import re

root = Path(__file__).resolve().parent.parent
text = (root / "FEATURES.md").read_text(encoding="utf-8")
pattern = re.compile(r"^- \[([ x])\] \*\*([A-Z]\d{2}) · (First|Launch|Next|Explore) · (.+?)\*\* — (.+)$")
groups = {}
ids = set()
stages = Counter()
for line in text.splitlines():
    if line.startswith("## "):
        group = line[3:]
        groups[group] = []
    elif line.startswith("- ["):
        match = pattern.fullmatch(line)
        if match is None:
            raise ValueError(f"Unexpected task syntax in {line}")
        flag, code, stage, label, detail = match.groups()
        if code in ids:
            raise ValueError(f"Duplicate ID {code}")
        ids.add(code)
        stages[stage] += 1
        checked = "checked" if flag == "x" else ""
        groups[group].append(f"""<label data-stage="{stage}"><input type="checkbox" id="{code}" {checked}>
        <span><b>{escape(label)}</b><span class="detail">{escape(detail)}</span></span>
        <small><strong>{stage}</strong> {code}</small></label>""")
if any(not items for items in groups.values()) or not groups:
    raise ValueError("Empty feature group")
sections = []
options = []
for idx, (name, items) in enumerate(groups.items()):
    sections.append(f'<section data-group="{idx}"><h2>{escape(name)}</h2><div class="items">{"".join(items)}</div></section>')
    options.append(f'<option value="{idx}">{escape(name)}</option>')
stages_html = "".join(f'<option value="{s}">{s} ({stages[s]})</option>' for s in ["First", "Launch", "Next", "Explore"])
icon = base64.b64encode((root / "design/icons/Crease.svg").read_bytes()).decode("ascii")
template = (root / "scripts/tracker.template.html").read_text(encoding="utf-8")
page = (template.replace("{{icon}}", icon).replace("{{stages}}", stages_html)
        .replace("{{groups}}", "".join(options)).replace("{{sections}}", "\n".join(sections))
        .replace("{{count}}", str(len(ids))))
(root / "roadmap.html").write_text(page, encoding="utf-8")
print(f"{len(ids)} items across {len(groups)} areas, {dict(stages)}")
