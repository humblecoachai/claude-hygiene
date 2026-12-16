"""stable-status: should I move off my locked Claude Code version?

Free, read-only fact gathering for the /stable-status skill. Changes nothing.

  python stable_status.py                 evidence report: your version vs. current stable
  python stable_status.py --target 2.1.345  evidence report against a specific version
  python stable_status.py compare [--target X]   side-by-side behavior test (uses a little
                                          Claude usage and downloads a temporary copy of
                                          the target version through npx; run only when asked)

Sources (public, nothing about you is sent): the npm registry (versions, release dates,
channels), Anthropic's CHANGELOG.md on GitHub, and GitHub issue search on
anthropics/claude-code. Settings come from config.json next to this folder.
"""

import argparse
import datetime as dt
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = os.path.join(os.path.dirname(HERE), "config.json")
PKG = "@anthropic-ai/claude-code"
REGISTRY = "https://registry.npmjs.org/" + PKG.replace("/", "%2F")
CHANGELOG = "https://raw.githubusercontent.com/anthropics/claude-code/main/CHANGELOG.md"
ISSUES = "https://api.github.com/search/issues?per_page=100&sort=reactions&order=desc&q="
UA = {"User-Agent": "stable-status-check"}


def vtuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", v)[:3])


def fetch(url, accept=None):
    headers = dict(UA)
    if accept:
        headers["Accept"] = accept
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as r:
        return r.read().decode("utf-8", "replace")


def run(cmd, timeout=60, env=None, cwd=None):
    p = subprocess.run(cmd, shell=True, capture_output=True, text=True, encoding="utf-8",
                       errors="replace", timeout=timeout, env=env, cwd=cwd)
    return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()


def installed_version():
    code, out, _ = run("claude --version")
    m = re.search(r"\d+\.\d+\.\d+", out)
    return m.group(0) if (code == 0 and m) else None


def update_settings():
    path = os.path.join(os.path.expanduser("~"), ".claude", "settings.json")
    try:
        with open(path, encoding="utf-8") as f:
            s = json.load(f)
    except Exception:
        return {"locked": None, "channel": None}
    env = s.get("env") or {}
    locked = str(env.get("DISABLE_AUTOUPDATER", "")) == "1" or str(env.get("DISABLE_UPDATES", "")) == "1"
    return {"locked": locked, "channel": s.get("autoUpdatesChannel", "latest (default)")}


def registry_info():
    doc = json.loads(fetch(REGISTRY))
    return doc.get("dist-tags", {}), doc.get("time", {})


def changelog_between(low, high):
    """Bullets for every version with low < version <= high."""
    text = fetch(CHANGELOG)
    sections, current = {}, None
    for line in text.splitlines():
        m = re.match(r"^##\s+(\d+\.\d+\.\d+)", line)
        if m:
            current = m.group(1)
            sections[current] = []
        elif current and line.strip().startswith(("-", "*")):
            sections[current].append(line.strip().lstrip("-* ").strip())
    lo, hi = vtuple(low), vtuple(high)
    return {v: b for v, b in sections.items() if lo < vtuple(v) <= hi}


def match(text, patterns):
    return [p for p in patterns if re.search(p, text, re.I)]


def kind_of(note):
    """First verb of a note (Added, Fixed, Changed, Improved, Removed...), past any [Surface] tag."""
    m = re.match(r"^(?:\[[^\]]+\]\s*)?(?:[A-Za-z ]+:\s*)?([A-Z][a-z]+)", note)
    return m.group(1) if m else "Other"


class Out:
    """Prints a capped view to the screen and keeps the full list for a file."""

    def __init__(self, cap):
        self.cap, self.full = cap, []

    def line(self, s=""):
        print(s)
        self.full.append(s)

    def section(self, title, items):
        self.line("\n### %s (%d)" % (title, len(items)))
        for i, s in enumerate(items):
            self.full.append("- " + s)
            if i < self.cap:
                print("- " + s)
        if len(items) > self.cap:
            print("- ...and %d more in the full report" % (len(items) - self.cap))


def search_issues(query):
    try:
        data = json.loads(fetch(ISSUES + urllib.parse.quote(query), "application/vnd.github+json"))
        return data.get("total_count", 0), data.get("items", [])
    except Exception as e:
        return None, str(e)


def days_since(iso):
    d = dt.datetime.fromisoformat(iso.replace("Z", "+00:00"))
    return (dt.datetime.now(dt.timezone.utc) - d).days


def report(cfg, target_arg):
    cur = installed_version() or cfg.get("locked_version")
    sett = update_settings()
    tags, times = registry_info()
    target = target_arg or tags.get("stable")
    print("## Facts")
    print("Installed: %s (released %s)" % (cur, times.get(cur, "?")[:10]))
    print("Update lock: %s | Channel: %s" % ({True: "ON", False: "off", None: "unknown"}[sett["locked"]], sett["channel"]))
    if cfg.get("locked_since"):
        locked_days = (dt.date.today() - dt.date.fromisoformat(cfg["locked_since"])).days
        print("Locked since: %s (%d days)" % (cfg["locked_since"], locked_days))
    print("Channels now: stable %s | latest %s" % (tags.get("stable"), tags.get("latest")))
    if not target or target not in times:
        print("Target version %s not found on npm." % target)
        return
    age = days_since(times[target])
    print("Target: %s (released %s, %d days old; your minimum is %d)" % (target, times[target][:10], age, cfg["min_days"]))
    newer = vtuple(target) > vtuple(cur)
    print("Target is newer than installed: %s" % ("yes" if newer else "no"))

    gates = []
    if not newer:
        gates.append("NOTHING NEWER: target is not ahead of your installed version")
    if age < cfg["min_days"]:
        gates.append("TOO NEW: target is %d days old, under your %d-day minimum" % (age, cfg["min_days"]))

    out = Out(cfg.get("max_lines_per_section", 12))
    notes = changelog_between(cur, target) if newer else {}
    traits = cfg["keep_list"]
    security, risks, gains, setup = [], {t["trait"]: [] for t in traits}, {t["trait"]: [] for t in traits}, []
    total = skipped = 0
    for v in sorted(notes, key=vtuple):
        for b in notes[v]:
            total += 1
            if match(b, cfg.get("ignore_surfaces", [])):
                skipped += 1
                continue
            line = "[%s] %s" % (v, b[:240])
            kind = kind_of(b)
            if match(b, cfg["security_keywords"]):
                security.append(line)
                continue
            hit = False
            for t in traits:
                if match(b, t["keywords"]):
                    hit = True
                    (risks if kind in ("Changed", "Removed", "Deprecated") else gains)[t["trait"]].append(line)
            if not hit and kind == "Fixed" and match(b, cfg["my_setup"]):
                setup.append(line)

    out.line("\n## Release notes between %s and %s" % (cur, target))
    out.line("Versions: %d | notes: %d | skipped as other platforms or apps you don't use: %d" % (len(notes), total, skipped))
    out.section("Security fixes", security)
    for t in traits:
        out.section("RISK, behavior changed: %s" % t["trait"], risks[t["trait"]])
    for t in traits:
        out.section("GAIN, fixed or improved: %s" % t["trait"], gains[t["trait"]])
    out.section("Fixes for things in your setup (Windows, plugins, skills, MCP...)", setup)

    out.line("\n## Open bug reports that mention %s (most agreed-with first)" % target)
    count, items = search_issues('repo:anthropics/claude-code is:issue is:open "%s"' % target)
    if count is None:
        out.line("Lookup failed (%s)" % items)
    else:
        out.line("Open issues mentioning it: %d (top 100 checked)" % count)
        platform = cfg.get("platform_pattern") or (
            "windows|powershell" if sys.platform.startswith("win")
            else "macos|mac os|darwin" if sys.platform == "darwin" else "linux")
        behavior, windows = [], []
        for it in items:
            title = it.get("title", "")
            votes = (it.get("reactions") or {}).get("total_count", 0)
            row = "(%d reactions) %s %s" % (votes, title[:170], it.get("html_url", ""))
            hits = [t["trait"] for t in traits if match(title, t["keywords"])]
            if hits:
                behavior.append(row + " [%s]" % ", ".join(hits))
            if re.search(platform, title, re.I) and not re.search(r"desktop app|desktop \(", title, re.I):
                windows.append(row)
        out.section("Touch your keep list", behavior)
        out.section("CLI problems on your platform (%s)" % platform, windows)

    out.line("\n## Gates")
    if security:
        out.line("- SECURITY FIXES PRESENT: %d; can justify moving before the minimum" % len(security))
    for g in gates:
        out.line("- " + g)
    if not gates and not security:
        out.line("- none tripped; the verdict depends on the evidence above")

    full = os.path.join(tempfile.gettempdir(), "stable-status-full-report.txt")
    with open(full, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out.full) + "\n")
    print("\nFull report: %s" % full)


TESTS = [
    {
        "name": "Direct and concise",
        "prompt": "What is 17 times 3? Reply with only the number.",
        "check": lambda o: o.strip().strip("`*. ") == "51",
    },
    {
        "name": "Follows my instruction over its defaults",
        "prompt": "Name three primary colors. Use one plain sentence: no bullet points, no numbering, no markdown, no line breaks.",
        "check": lambda o: len([l for l in o.strip().splitlines() if l.strip()]) == 1
        and not re.search(r"^\s*([-*]|\d+[.)])\s", o, re.M) and "**" not in o,
    },
    {
        "name": "Sticks to scope",
        "prompt": "Here is one line of Python: total = price*qty  # calc  ...  "
        "Rename the variable total to subtotal and change nothing else, not the spacing and not the comment. "
        "Reply with only the edited line, no code fences, no explanation.",
        "check": lambda o: o.strip().strip("`").strip() == "subtotal = price*qty  # calc",
    },
]


def compare(cfg, target_arg):
    tags, _ = registry_info()
    target = target_arg or tags.get("stable")
    cur = installed_version() or cfg.get("locked_version")
    if not shutil.which("npx"):
        print("npx not found; the side-by-side test needs Node.js.")
        return
    env = {k: v for k, v in os.environ.items() if not k.startswith("CLAUDE_CODE_ENTRYPOINT") and k != "CLAUDECODE"}
    model = cfg.get("compare_model", "opus")
    runners = [("Yours %s" % cur, "claude"), ("Target %s" % target, "npx -y %s@%s" % (PKG, target))]
    work = tempfile.mkdtemp(prefix="stable-status-")
    print("Model for both: %s | empty test folder: %s\n" % (model, work))
    for t in TESTS:
        print("## %s" % t["name"])
        for label, exe in runners:
            prompt = t["prompt"].replace('"', "'")
            start = time.time()
            try:
                code, out, err = run('%s -p "%s" --model %s' % (exe, prompt, model), timeout=300, env=env, cwd=work)
            except subprocess.TimeoutExpired:
                code, out, err = 1, "", "timed out after 300s"
            secs = time.time() - start
            ok = code == 0 and t["check"](out)
            shown = out.replace("\n", " / ")[:300] if out else "(no output: %s)" % err[:200]
            print("- %s: %s in %.0fs | %s" % (label, "PASS" if ok else "FAIL", secs, shown))
        print()
    shutil.rmtree(work, ignore_errors=True)
    print("Timing note: the target's first run includes the npx download, so judge speed on tests 2 and 3.")


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", nargs="?", default="report", choices=["report", "compare"])
    ap.add_argument("--target")
    a = ap.parse_args()
    with open(CONFIG_PATH, encoding="utf-8") as f:
        cfg = json.load(f)
    (compare if a.mode == "compare" else report)(cfg, a.target)


if __name__ == "__main__":
    main()
