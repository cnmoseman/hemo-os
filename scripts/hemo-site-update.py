#!/usr/bin/env python3
"""hemo-site-update.py — bring the live site's role data in line with manifest/roles.yml.

Run it on a clone of the public repo's gh-pages branch (the live site), never on Dev's
website/ copy (see RELEASE.md step 10):

    scripts/hemo-site-update.py ~/hemo-site            # rewrite in place, print a report
    scripts/hemo-site-update.py ~/hemo-site --check    # report only, change nothing

What it does:
  docs/index.html  regenerates the tool catalog (<ul id="toollist">) from roles.yml:
                   one entry per tool, tagged with every role that installs it. Each
                   entry keeps its existing link and description (matched by lowercase
                   data-name). A new tool takes them from docs/roles/*.md, or from
                   EXTRA below; a tool with neither stops the run, so add it to EXTRA.
  index.html       sets each role card's n: to the role's tool count, and checks
                   every "Everything in the base" kit count against its <li> items.
                   The featured tools:[...] list on each card is reported, not
                   changed: if one is no longer in the role, edit it by hand.
It never touches download links, GoatCounter ids, or prose. Those are step 10.1.
"""
import html
import pathlib
import re
import sys

import yaml

DEV = pathlib.Path(__file__).resolve().parent.parent
ORDER = ["red_team", "pentest", "web", "vuln_assessor", "reverse", "blue_host", "blue_net"]
NAMES = {"red_team": "Red Team", "pentest": "Penetration Testing", "web": "Web &amp; API Testing",
         "vuln_assessor": "Vulnerability Assessment", "reverse": "Reverse Engineering",
         "blue_host": "Blue Team Host Analyst", "blue_net": "Blue Team Network Analyst"}
# Link + description for tools that have neither a catalog entry nor a docs/roles row.
EXTRA = {
    "python3-ropgadget": ("https://github.com/JonathanSalwan/ROPgadget", "ROP gadget finder for exploit development"),
}
# A renamed package keeps the old entry's text: new name -> old data-name.
RENAMED = {"python3-ldapdomaindump": "ldapdomaindump"}

LI = re.compile(r'<li class="tool" data-roles="([^"]*)" data-name="([^"]*)"><div class="t-h">'
                r'<a href="([^"]*)"[^>]*><code>([^<]*)</code></a>.*?<p>(.*?)</p></li>')


def md_inline(s):
    """`code` -> <code>code</code> for descriptions taken from markdown."""
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", s)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    check = "--check" in sys.argv
    if len(args) != 1:
        sys.exit(__doc__)
    site = pathlib.Path(args[0]).expanduser()
    roles = yaml.safe_load((DEV / "manifest/roles.yml").read_text())["roles"]

    # ---- docs catalog
    dp = site / "docs/index.html"
    ds = dp.read_text()
    old = {m.group(2).lower(): (m.group(3), m.group(5)) for m in LI.finditer(ds)}
    for new, was in RENAMED.items():
        if was in old:
            old.setdefault(new, old[was])
    doc = {}
    for f in (DEV / "docs/roles").glob("*.md"):
        for m in re.finditer(r"^\| `([^`]+)` \| (.*?) \| \[[^\]]*\]\(([^)]+)\) \|", f.read_text(), re.M):
            doc[m.group(1).lower()] = (m.group(3), md_inline(html.escape(m.group(2), quote=False)))
    tools = {}
    for r in ORDER:
        for t in roles[r]["tools"]:
            tools.setdefault(t, []).append(r)
    out, added, missing = [], [], []
    for t in sorted(tools, key=str.lower):
        k = t.lower()
        src = old.get(k) or EXTRA.get(k) or doc.get(k)
        if not src:
            missing.append(t)
            continue
        if k not in old:
            added.append(t)
        url, desc = src
        tags = "".join(f'<span class="tg" style="--rc:var(--c-{r})" title="{NAMES[r]}">{NAMES[r]}</span>'
                       for r in tools[t])
        out.append(f'<li class="tool" data-roles="{" ".join(tools[t])}" data-name="{k}"><div class="t-h">'
                   f'<a href="{url}" target="_blank" rel="noopener"><code>{t}</code></a>'
                   f'<span class="tags">{tags}</span></div><p>{desc}</p></li>')
    if missing:
        sys.exit(f"no link/description for: {', '.join(missing)} — add them to EXTRA in {__file__}")
    gone = sorted(set(old) - {t.lower() for t in tools} - set(RENAMED.values()))
    print(f"catalog: {len(out)} tools; added {added or 'none'}; removed {gone or 'none'}")
    head = '<ul class="tools" id="toollist">\n'
    a = ds.index(head) + len(head)
    b = ds.index("</ul>", a)
    ds_new = ds[:a] + "\n".join(out) + "\n" + ds[b:]

    # ---- home page role cards + base kits
    ip = site / "index.html"
    s = ip.read_text()
    for r in ORDER:
        n = len(roles[r]["tools"])
        m = re.search(r"(\{id:'%s',[^\n]*?n:)(\d+|null)," % r, s)
        if not m:
            sys.exit(f"index.html: no role card for {r}")
        if m.group(2) != str(n):
            print(f"role {r}: n {m.group(2)} -> {n}")
            s = s[:m.start(2)] + str(n) + s[m.end(2):]
        card = s[m.start():s.find("}", s.find("tools:[", m.start()))]
        feat = re.search(r"tools:\[([^\]]*)\]", card)
        if feat:
            for t in re.findall(r"'([^']+)'", feat.group(1)):
                if t not in roles[r]["tools"]:
                    print(f"role {r}: featured tool '{t}' is not in roles.yml — edit index.html by hand")
    total = 0
    for k in re.finditer(r'<div class="kit"><h4>([^<]*)<small>(\d+)</small></h4><ul>(.*?)</ul></div>', s):
        items = k.group(3).count("<li>")
        if "Firefox add-ons" not in k.group(1):
            total += items
        if items != int(k.group(2)):
            print(f"base kit '{k.group(1).strip()}': says {k.group(2)}, lists {items} — fix by hand")
    m = re.search(r"Everything in the base</span><small>(\d+) packages", s)
    if m and int(m.group(1)) != total:
        print(f"base total: {m.group(1)} -> {total}")
        s = s[:m.start(1)] + str(total) + s[m.end(1):]

    if check:
        print("--check: nothing written")
        return
    dp.write_text(ds_new)
    ip.write_text(s)
    print("written; review with: git -C", site, "diff --stat")


if __name__ == "__main__":
    main()
