# tools/rig/checks/check_assistant_code.py
"""Code blocks in the assistant's replies: a ```text block (text, txt,
plain, plaintext, output, log), or one whose fence names no language, is
shown as written, with no syntax colours (Highlight.js), and a block in a
language, or under a name it doesn't know, still has them. The words of
a reply take the colours of what they are in Markdown (a heading, strong
words, inline code: assistant.markdown, MarkdownInk), the body none."""

RIG = {"group": "assistant-code"}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# the rich text the pane made of a code block holding `needle`
BLOCK = ("(function walk(i, n) { if (!i) return null; if (typeof i.text === 'string' && i.text.indexOf('pre-wrap') >= 0 && i.text.indexOf(n) >= 0) return i.text;"
         " for (const k of (i.children || [])) { const f = walk(k, n); if (f) return f; }"
         " if (i.contentItem && i.contentItem !== i) return walk(i.contentItem, n); return null; })(%s, %r)")


def check_text_block_is_plain(rig):
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.chat.add('claude', \"Here:\\n\\n```text\\nit's done: if the fan stops, return it\\n```\\n\\n```python\\ndef go(): return 'x'\\n```\")")
    rig.ipc("assistant", "chat")
    rig.wait_probe(PANE + "?.tab ?? ''", "chat")
    rig.settle(0.8)
    try:
        plain = rig.wait_for(lambda: rig.probe(BLOCK % (PANE, "the fan stops")), 10, what="the text block on the plate")
        assert "<span" not in plain, "the ```text block is coloured: %s" % plain[:300]
        assert "it's done: if the fan stops, return it" in plain, plain[:300]
        code = rig.wait_for(lambda: rig.probe(BLOCK % (PANE, "go")), 10, what="the python block on the plate")
        assert "<span" in code, "the ```python block lost its colours: %s" % code[:300]
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")


def check_bare_fence_is_plain(rig):
    # a bare ``` holding a note: its words aren't keywords, and the "/*" of
    # a path doesn't make the rest a comment (the window-fixes note did both)
    note = "DO NOT TOUCH\\n- for each file in modules/planner/* and\\n- services/Hypr.qml first"
    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.chat.add('claude', \"Note:\\n\\n```\\n%s\\n```\\n\\n```weird\\nif (x) return 'y'\\n```\")" % note)
    rig.ipc("assistant", "chat")
    rig.wait_probe(PANE + "?.tab ?? ''", "chat")
    rig.settle(0.8)
    try:
        plain = rig.wait_for(lambda: rig.probe(BLOCK % (PANE, "DO NOT TOUCH")), 10, what="the bare block on the plate")
        assert "<span" not in plain, "the bare ``` block is coloured: %s" % plain[:300]
        assert "modules/planner/* and" in plain, plain[:300]
        other = rig.wait_for(lambda: rig.probe(BLOCK % (PANE, "return")), 10, what="the ```weird block on the plate")
        assert "<span" in other, "a block under an unknown name lost the generic colours: %s" % other[:300]
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")


# the colour MarkdownInk set where `words` are first found in the reply
# (a MarkdownInk is no Item: it is among its TextEdit's resources)
INK = ("(function(t) { const inks = (function walk(i, out) { if (!i) return out;"
       " for (const r of (i.resources || [])) if (r.objectName === 'markdownInk') out.push(r);"
       " for (const k of (i.children || [])) walk(k, out); if (i.contentItem && i.contentItem !== i) walk(i.contentItem, out); return out; })(%s, []);"
       " for (const k of inks) { const c = k.colourOf(t); if (c) return c; } return inks.length ? '' : null; })(%%r)" % PANE)


def check_reply_is_coloured_by_element(rig):
    mark = rig.mark()

    def ink(words, want, what):
        want = rig.probe("String(Colours.%s)" % want) if want and not want.startswith("#") else want
        rig.wait_for(lambda: rig.probe(INK % words) == want, 10, what="%s (%r wanted)" % (what, want))

    rig.probe("Assistant.chat.clear()")
    rig.probe("Assistant.chat.add('claude', \"# Reactor log\\n\\nCore **stable** by `crit-shell help`, as written.\\n\\n## Checks\\n\\n- rods in\")")
    rig.ipc("assistant", "chat")
    rig.wait_probe(PANE + "?.tab ?? ''", "chat")
    try:
        ink("Reactor log", "coolant", "the # heading")
        ink("Checks", "pink", "the ## heading")
        ink("stable", "bright", "the strong word")
        ink("crit-shell help", "uranium", "the inline code")
        ink("as written", "", "the body")
        # a colour of your own, live
        rig.probe("Config.assistant.markdown.heading2 = '#123456'")
        ink("Checks", "#123456", "the ## heading in the colour set")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe("Config.assistant.markdown.heading2 = ''")
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
