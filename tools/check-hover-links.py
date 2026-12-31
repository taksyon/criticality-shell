#!/usr/bin/env python3
# tools/check-hover-links.py
"""Look up every web address the editor's hover card can show from what the
shell holds: the links in its own tables (assets/docs/*.tsv), the ones in
the language servers' recorded answers (tools/rig/checks/hover/answers.json,
Nix's `@docroot@` links as the card rewrites them), and rust-analyzer's
links as the card puts them right (tools/rig/checks/hover/rust_links.json:
the page each should lead to is there, and of the ones changed, how many
led nowhere before).

    tools/check-hover-links.py [-j N]

It needs the network, so no rig run includes it: run it by hand after the
tables are made anew, the answers recorded again, or the rules in
plugin/src/hovertidy.cpp (rustLinks) change. Exit status 1 if a page is
not there. A site that answers a script with 403 or 429 is listed, not
counted."""

import argparse
import concurrent.futures
import glob
import json
import os
import re
import sys
import urllib.error
import urllib.request

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
URL = re.compile(r"https?://[^\s)\\\"\]>`']+")
# written in the docs as examples, not links to follow
EXAMPLES = ("http://www.mysite.com/", "http://qt-project.org", "http://www.w3.org/XML/1998/namespace", "http://www.w3.org/2000/xmlns/")


# crates.io answers anything but a browser's Accept with 404
BROWSER = {"User-Agent": "link-check", "Accept": "text/html"}


def status(url):
    """200, another status, or the error's name."""
    for method in ("HEAD", "GET"):
        req = urllib.request.Request(url.split("#")[0], method=method, headers=BROWSER)
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status
        except urllib.error.HTTPError as e:
            if method == "GET" or e.code not in (403, 405, 501):
                return e.code
        except (urllib.error.URLError, OSError) as e:
            return type(getattr(e, "reason", e)).__name__
    return 0


def collect():
    """{url: where it is from}"""
    urls = {}
    for path in sorted(glob.glob(os.path.join(REPO, "assets", "docs", "*.tsv"))):
        with open(path) as f:
            for u in URL.findall(f.read()):
                u = u.rstrip(".,")
                if not u.startswith(EXAMPLES):
                    urls.setdefault(u, os.path.relpath(path, REPO))
    hover = os.path.join(REPO, "tools", "rig", "checks", "hover")
    with open(os.path.join(hover, "rust_links.json")) as f:
        rust = json.load(f)["links"]
    with open(os.path.join(hover, "answers.json")) as f:
        said = json.dumps(json.load(f), ensure_ascii=False)
    for u in URL.findall(said):
        u = u.rstrip(".,")
        if "doc.rust-lang.org" in u:
            page = u.split("#")[0]
            if page not in rust:
                sys.exit("answers.json has %s, which rust_links.json does not: add it there, with what the card makes of it" % page)
            continue
        urls.setdefault(u, "answers.json")
    for d in re.findall(r"@docroot@/([^)\s#\\\"]+)\.md", said):
        urls.setdefault("https://nix.dev/manual/nix/latest/%s.html" % d, "answers.json, Nix's @docroot@")
    for given, shown in rust.items():
        urls.setdefault(shown, "rust_links.json")
    return urls, rust


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", type=int, default=6, help="lookups at a time")
    args = ap.parse_args()
    urls, rust = collect()
    changed = sorted(g for g, s in rust.items() if g != s)
    with concurrent.futures.ThreadPoolExecutor(args.j) as pool:
        got = dict(zip(urls, pool.map(status, urls)))
        before = dict(zip(changed, pool.map(status, changed)))
    bad = {u: c for u, c in got.items() if c != 200}
    refused = {u: c for u, c in bad.items() if c in (403, 429)}
    for u, c in sorted(bad.items()):
        print("%s  %s  (%s)" % (c, u, urls[u]))
    dead = sum(1 for c in before.values() if c == 404)
    print("%d addresses: %d there, %d not, %d refused a script" % (len(got), len(got) - len(bad), len(bad) - len(refused), len(refused)))
    print("rust-analyzer's links: %d put right, %d of which led nowhere as given" % (len(changed), dead))
    return 1 if len(bad) > len(refused) else 0


if __name__ == "__main__":
    sys.exit(main())
