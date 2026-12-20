#!/usr/bin/env python3
# tools/gen-words.py
"""The on-screen keyboard's swipe-typing word list.

    gen-words.py OUT [LANG] [COUNT]

Writes OUT as lines of "word zipf": the COUNT (40000) commonest LANG (en)
words from the wordfreq package's lists, commonest first, with their Zipf
frequency (log10 of occurrences per billion words; "the" is about 7.7).
Only words spelt with a-z and apostrophes are kept: the keyboard's letters
page is what a swipe crosses. assets/words/en.txt, which ships with
the shell, was made by this (see the note beside it); osk.words names another list in
the same form (the frequency is optional).
"""

import re
import sys

from wordfreq import top_n_list, zipf_frequency


def main() -> None:
    out = sys.argv[1]
    lang = sys.argv[2] if len(sys.argv) > 2 else "en"
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 40000
    ok = re.compile(r"^[a-z]+(?:'[a-z]+)*$")
    lines = []
    # more than asked for: the list has numbers and other scripts to drop
    for w in top_n_list(lang, count * 3):
        if not ok.match(w):
            continue
        # one-letter words: only the real ones
        if len(w) == 1 and w not in ("a", "i"):
            continue
        lines.append(f"{w} {zipf_frequency(w, lang):.2f}")
        if len(lines) >= count:
            break
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{out}: {len(lines)} words")


if __name__ == "__main__":
    main()
