<!-- assets/words/README.md -->
# Word lists

`en.txt` is the on-screen keyboard's swipe-typing list: the 40,000
commonest English words spelt with a-z and apostrophes, commonest first,
each with its Zipf frequency. `tools/gen-words.py` made it from the
frequency lists of [wordfreq](https://github.com/rspeer/wordfreq) (Robyn
Speer and contributors), and makes one for another language the same way:

    tools/gen-words.py assets/words/en.txt [LANG] [COUNT]

wordfreq's data, and so this list drawn from it, is under the Creative
Commons Attribution-ShareAlike 4.0 licence
(<https://creativecommons.org/licenses/by-sa/4.0/>); wordfreq's own README
names the corpora behind it. The rest of this repository is under the
licence in `LICENSE`.
