#!/usr/bin/env python3
"""Turns the six legal pages from preview into final pages.

    python3 tool/finalize_legal_pages.py 2027-01-05 --apple-revocation-verified

The date is the day of publication. The flag states that a real iPhone test
showed that deleting an account revokes Sign in with Apple. Nothing is
published. Afterwards: LEGAL_RELEASE=1 flutter test test/legal_pages_test.dart
"""
import datetime
import pathlib
import re
import sys

MONTHS_AR = ("يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر").split()
MONTHS_EN = ("January February March April May June July August September October November December").split()

if len(sys.argv) != 3 or sys.argv[2] != "--apple-revocation-verified":
    sys.exit(__doc__)
day = datetime.date.fromisoformat(sys.argv[1])
arabic = lambda n: str(n).translate(str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩"))
dates = {"ar": f"{arabic(day.day)} {MONTHS_AR[day.month - 1]} {arabic(day.year)}",
         "en": f"{day.day} {MONTHS_EN[day.month - 1]} {day.year}"}

folder = pathlib.Path(__file__).resolve().parent.parent / "web/pages/bakasa"
final = {}
for page in ("privacy", "terms", "delete-account"):
    for lang, suffix in (("ar", ""), ("en", "-en")):
        path = folder / f"{page}{suffix}.html"
        html = path.read_text(encoding="utf-8")
        steps = [
            (r"<!-- PREVIEW: .*?-->\n", "", 1),
            (r'<meta name="robots" content="noindex, nofollow">\n', "", 1),
            (r'<div class="preview-bar"[^>]*data-draft-banner>.*?</div>\n', "", 1),
            (r'<span class="pending" data-decision="D4">.*?</span>', dates[lang], 1),
            (r'<span class="pending" data-decision="D13">(.*?)</span>', r"\1", int(page == "delete-account")),
        ]
        for pattern, new, wanted in steps:
            html, count = re.subn(pattern, new, html, flags=re.S)
            if count != wanted:
                sys.exit(f"STOP: {path.name}: {count} x {pattern[:40]}, expected {wanted}. Nothing was changed.")
        if 'class="pending"' in html or "data-decision" in html:
            sys.exit(f"STOP: {path.name}: a marker is left. Nothing was changed.")
        final[path] = html
for path, html in final.items():
    path.write_text(html, encoding="utf-8")
print("Final pages, effective", dates["en"], "/", dates["ar"])
