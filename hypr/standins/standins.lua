-- hypr/standins/standins.lua
-- The compositor's half of the stand-ins: over a restart of the shell, a
-- window with the old window's picture holds the place of each of the
-- shell's app windows, so that nothing on screen moves.
--
-- hypr/standins/shell.qml (the other half, a small process of its own) runs
-- this in Hyprland over `hyprctl eval` and says which windows there are.
-- Each stand-in opens far off the screen, floating. Then, all inside the
-- event Hyprland sends as an old window goes, and before it lays anything
-- out again, the stand-in changes places with it: the tile, the place among
-- the floating windows, the tab of a group, the fullscreen, the keyboard.
-- The new shell's window opens floating at the very same box and changes
-- places with the stand-in the same way. It is see-through for a moment yet,
-- with the stand-in over it, until it has drawn itself; then the stand-in is
-- closed. What happens inside one event is never drawn, and no other window
-- is told of it.
--
-- Nothing of it is a setting: the rules name only the windows concerned,
-- and go with the last stand-in. A config reload wipes the lot (Hyprland
-- starts a new Lua): the process runs this again as it hears of it, and it
-- takes up from where the windows are.
--
-- In _G.criticalityStandIns while any stands:
--   drawn(n)       the process: that stand-in shows its picture
--   ready()        true once they all do
--   expect(title, o)  that window is about to open: its rules are made anew.
--                  For who makes a rule for the same window (the later one
--                  wins): call it after yours. Its place is kept longer than
--                  the others' (finish). o.tells: it will be said when it
--                  has drawn itself (settled). With no title: every one's
--                  rules
--   only(titles)   no window but these will open: the others' places are
--                  given up now
--   settled(address)  that new window has drawn itself: its stand-in goes
--   has(address)   that window is being seen to its place: whoever else would
--                  put it there leaves it alone
--   due()          one that was said to be about to open has not yet, or
--                  one has and is drawing itself behind its stand-in
--   finish(ms)     the ones no window has come for by then are closed, the
--                  ones expected a good while later

-- a stand-in's title is its window's with this after it, once for the first
-- stand-in, twice for the second and so on: a word joiner, which has no
-- width, so a group's tab reads the same and no rule or list that goes by
-- the title takes it for the window
local MARK = "\u{2060}"
-- how far left of its monitor a stand-in waits, and what counts as waiting
local AWAY = -30000
local AWAY_BEFORE = -15000
-- how long (ms) a new window has to draw itself behind the stand-in: its
-- first picture is drawn at a guess of the scale, and not yet laid out
local SETTLE = 500
-- the same for one whose shell says when it has: the longest that is waited for
local SETTLE_MOST = 5000
-- how long (ms) after the rest a place is given up whose window was said to
-- be about to open: a shell with twenty of them takes its time
local OVERDUE = 10000
-- the tag that keeps it from being seen meanwhile
local VEILED = "criticality-veiled"
-- and the one that keeps a window beside it from being animated: the
-- keyboard may leave that for an instant and come back, and its border would
-- fade out and in for it
local STILL = "criticality-still"

local function marks(title)
    local _, n = title:gsub(MARK, "")
    return n
end

-- text as a pattern that matches just that (RE2)
local function exactly(text)
    return (text:gsub("[%.%*%+%?%^%$%{%}%(%)%|%[%]%\\]", "\\%0"))
end

local function run(what)
    hl.dispatch(what)
end

-- The pointer stays where it is: Hyprland moves it into the window a
-- dispatch swaps or focuses, unless told not to.
local function quietly(f)
    local was = hl.get_config("cursor.no_warps")
    hl.config({ cursor = { no_warps = true } })
    local ok, err = pcall(f)
    hl.config({ cursor = { no_warps = was == true } })
    return ok, err
end

-- a window's workspace as a rule names it
local function selector(ws)
    return ws and ws.addressable_name
end

local function json(v)
    if type(v) == "string" then
        return '"' .. v:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"'
    elseif type(v) ~= "table" then
        return tostring(v)
    elseif v[1] ~= nil or next(v) == nil then
        local t = {}
        for i, x in ipairs(v) do t[i] = json(x) end
        return "[" .. table.concat(t, ",") .. "]"
    end
    local t = {}
    for k, x in pairs(v) do t[#t + 1] = json(k) .. ":" .. json(x) end
    return "{" .. table.concat(t, ",") .. "}"
end

-- the outlines of windows: the hyprshapes plugin, or the shell's own plugin
-- from before that was one of its own
local function shapes()
    return hl.plugin and (hl.plugin.hyprshapes or hl.plugin.shape)
end
local function shape(w)
    local ok, spec = pcall(function() return shapes().get("address:" .. w.address) end)
    return ok and type(spec) == "string" and spec or nil
end

local S = {}

-- The windows of those processes that can have a stand-in, as JSON for the
-- process: each with what hold() below takes. None at all where a stand-in
-- could not wait out of sight. `ask` where a picture of a window would have
-- Hyprland ask you first.
function S.list(pids)
    local list, of = {}, {}
    for _, pid in ipairs(pids) do of[pid] = true end
    -- (they could not wait out of sight)
    local onscreen = (hl.get_config("misc.float_force_onscreen") or 0) ~= 0
    if _G.criticalityStandIns and _G.criticalityStandIns.alive() then onscreen = true end
    for _, w in ipairs(hl.get_windows() or {}) do
        -- (the darkroom's plates are a see-through window that takes the
        -- pointer only where it draws: no picture can stand for that)
        if not onscreen and w.mapped and of[w.pid] and w.workspace and w.monitor
            and not (shape(w) or ""):find("^input") then
            list[#list + 1] = {
                n = #list + 1, pid = w.pid, address = w.address, class = w.class,
                title = w.title, first = w.initial_title, workspace = selector(w.workspace),
                x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y,
                mx = w.monitor.x, my = w.monitor.y, scale = w.monitor.scale,
            }
        end
    end
    return json({ windows = list, ask = hl.get_config("ecosystem.enforce_permissions") == true })
end

-- The slots { pid = the process, pids = the old shells', life = ms, settle =
-- ms in place of SETTLE, drawn = the slots whose stand-in shows its picture
-- already, slots = the list } held from here on.
function S.hold(o)
    local before = _G.criticalityStandIns
    if before then
        -- another restart's, still standing: it keeps them
        if before.pid ~= o.pid and before.alive() then error("stand-ins are up already") end
        before.off()
    end

    local M = { pid = o.pid }
    local drawn = {}
    for _, n in ipairs(o.drawn) do drawn[n] = true end
    -- (Not quite 0: Hyprland asks a window it draws at 0 for no pictures at
    -- all, and it would first draw itself at its new size once it is seen.
    -- This is a quarter of the smallest step of a colour; the blur behind it
    -- does not go by it, so there is none.)
    local veil = hl.window_rule({ match = { tag = VEILED }, opacity = "0.001 override 0.001 override 0.001 override", opaque = false, no_blur = true })
    local still = hl.window_rule({ match = { tag = STILL }, no_anim = true })
    local subs = {}
    local slots = o.slots
    local shells = {}
    for _, pid in ipairs(o.pids) do shells[pid] = true end

    local function windows()
        local all = {}
        for _, w in ipairs(hl.get_windows() or {}) do
            if w.mapped then all[#all + 1] = w end
        end
        return all
    end
    local function same(a, b)
        return a and b and a.address == b.address
    end
    local function away(w)
        return w.at.x < AWAY_BEFORE
    end

    local function index(group, w)
        for i, m in ipairs(group.members) do
            if same(m, w) then return i end
        end
    end

    -- Under a fullscreen or a maximised window nothing of the others is
    -- drawn, but for those Hyprland has marked as allowed over it: one that
    -- opens floating, is focused or is brought to the top. The mark stays
    -- until the window is sent to the bottom, or the fullscreen changes. So
    -- what was hidden there must not go to the top, or it is out in front.
    -- (The fullscreen one itself, its group and the pinned are never hidden.)
    local function beneath(w)
        local ws = w.workspace
        if not ws or not ws.has_fullscreen or w.pinned or w.allowed_over_fullscreen then return false end
        local full = ws.fullscreen_window
        return not same(full, w) and not (full and full.group and index(full.group, w))
    end
    -- in sight on a workspace where another may be hidden
    local function in_front(w)
        return w.workspace and w.workspace.has_fullscreen and not beneath(w)
    end
    local function raise(w)
        run(hl.dsp.window.alter_zorder({ mode = "top", window = w }))
    end
    local function lower(w)
        run(hl.dsp.window.alter_zorder({ mode = "bottom", window = w }))
    end

    -- `new` just over the floating window `was` among the others. There is
    -- only "to the top" and "to the bottom": it and all that were over it
    -- are brought to the top in their order, or, where one of those is
    -- hidden, all that were under it to the bottom. (Two of one workspace
    -- can change places so, if one is hidden there and the other is not:
    -- that is seen once nothing is fullscreen any more.)
    local function stack(was, new)
        local under, over, seen = {}, {}, false
        local down = beneath(was)
        local up = in_front(was)
        for _, x in ipairs(windows()) do
            if same(x, was) then
                seen = true
            elseif x.floating and not same(x, new) and not away(x) then
                local list = seen and over or under
                list[#list + 1] = x
                if seen and not up and beneath(x) then down = true end
            end
        end
        if down then
            lower(new)
            lower(was)
            for i = #under, 1, -1 do
                if not in_front(under[i]) then lower(under[i]) end
            end
        else
            raise(new)
            for _, x in ipairs(over) do
                if not beneath(x) then raise(x) end
            end
        end
    end

    local function fullscreen(w, internal, client)
        run(hl.dsp.window.fullscreen_state({ window = w, internal = internal, client = client, action = "set" }))
    end
    local function place(w, x, y)
        run(hl.dsp.window.move({ window = w, x = x, y = y }))
    end
    -- a floating window at a box. (One that was a tile a moment ago has the
    -- whole tile's box for its own yet, gaps and all, whatever it says, and
    -- both of these go by the difference to what it says: so until it is.)
    local function fit(w, x, y, width, height)
        for _ = 1, 4 do
            place(w, x, y)
            local at, size = w.at, w.size
            if at.x == x and at.y == y and size.x == width and size.y == height then return end
            run(hl.dsp.window.resize({ window = w, x = width, y = height }))
        end
        place(w, x, y)
    end
    -- the group's tab `was` in front again, if another was put there
    local function front(group, was)
        local i = index(group, was)
        if i and i ~= group.current_index then
            run(hl.dsp.group.active({ index = i, window = was }))
        end
    end

    local function pseudo(w, how)
        run(hl.dsp.window.pseudo({ window = w, action = how }))
    end
    local function sized(w, size)
        return w.size.x == size.x and w.size.y == size.y
    end

    -- another program's window is not animated for a moment. (It is looked
    -- up again at the end of that: it may have closed, and Hyprland shows
    -- an error for asking anything of it then, caught or not.)
    local function calm(address)
        local function tag(how)
            for _, w in ipairs(windows()) do
                if w.address == address then run(hl.dsp.window.tag({ tag = how .. STILL, window = w })) end
            end
        end
        tag("+")
        hl.timer(function() tag("-") end, { timeout = 100, type = "oneshot" })
    end
    -- Whichever window Hyprland gives the keyboard to for an instant in all
    -- that `f` does (the one under the pointer, mostly): none is animated
    -- for it. (An animation begun just now is over at once too.)
    local touched
    local function unseen(f)
        local mine = {}
        touched = mine
        local ok, err = quietly(f)
        touched = nil
        for address in pairs(mine) do calm(address) end
        return ok, err
    end

    -- As the window with the keyboard closes, Hyprland gives that to the last
    -- one that had it, which the stand-in is by then; but to the window under
    -- the pointer with input.focus_on_close = 1. So that is 0 until just
    -- after. (More may close before then: the first value read is yours.)
    local on_close
    local function keep_keys()
        on_close = on_close or hl.get_config("input.focus_on_close")
        if on_close ~= 1 then
            on_close = nil
            return
        end
        hl.config({ input = { focus_on_close = 0 } })
        hl.timer(function()
            if on_close then hl.config({ input = { focus_on_close = on_close } }) end
            on_close = nil
        end, { timeout = 1, type = "oneshot" })
    end

    -- `new` where `was` is: `was` floats out of the way (or is still in the
    -- group beside it) afterwards. `stays`: the keyboard stays with it
    local function change(was, new, stays)
        -- (all that is done here may have Hyprland look for the window
        -- under the pointer: the keyboard goes back to who had it)
        local keys = hl.get_active_window()
        if same(keys, was) and not stays then keys = new end
        local hidden = beneath(was)
        -- (what lies over a fullscreen window is hidden by its going and
        -- coming back)
        local front_ones = {}
        for _, x in ipairs(windows()) do
            if x.floating and x.workspace and was.workspace and x.workspace.addressable_name == was.workspace.addressable_name
                and in_front(x) and (x.fullscreen or 0) == 0 and not same(x, new) and not away(x) then
                front_ones[#front_ones + 1] = same(x, was) and new or x
            end
        end
        local internal, client = was.fullscreen or 0, was.fullscreen_client or 0
        if internal ~= 0 or client ~= 0 then fullscreen(was, 0, 0) end
        local group = was.group
        if group then
            local locked, cur = group.locked, group.current
            if locked then run(hl.dsp.group.lock({ window = was, action = "disable" })) end
            group:add(new, index(group, was))
            if not same(cur, was) then front(group, cur) end
            if locked then run(hl.dsp.group.lock({ window = new, action = "enable" })) end
            if was.floating then stack(was, new) end
        elseif was.floating then
            local at, size, pinned = was.at, was.size, was.pinned
            fit(new, at.x, at.y, size.x, size.y)
            if pinned and not new.pinned then run(hl.dsp.window.pin({ window = new, action = "enable" })) end
            stack(was, new)
        else
            local size = was.size
            run(hl.dsp.window.swap({ window = new, target = was }))
            -- (the swap lays them out while each still counts as what it
            -- was, so without the tile's gaps and border: its box again)
            pseudo(new, "enable")
            pseudo(new, "disable")
            -- One that did not fill its tile was pseudotiled, which Hyprland
            -- has no other way to say: so is this one.
            if not sized(new, size) then
                pseudo(new, "enable")
                if not sized(new, size) then run(hl.dsp.window.resize({ window = new, x = size.x, y = size.y })) end
                if not sized(new, size) then pseudo(new, "disable") end
                pseudo(was, "disable")
            end
        end
        if internal ~= 0 or client ~= 0 then fullscreen(new, internal, client) end
        -- (it opened floating, so it is allowed in front)
        if hidden and not beneath(new) then lower(new) end
        for _, x in ipairs(front_ones) do
            if beneath(x) then
                for _, y in ipairs(front_ones) do raise(y) end
                break
            end
        end
        -- (under a lock screen Hyprland refuses it, and may be unlocked at
        -- any moment: that is not asked here)
        if keys and not same(keys, hl.get_active_window()) then
            run(hl.dsp.focus({ window = keys }))
        end
    end

    -- a stand-in out of the group it is in, if it is in one, and floating
    local function loose(s)
        if s.group and s.group.size > 1 then s.group:remove(s) end
        if not s.floating then run(hl.dsp.window.float({ window = s, action = "enable" })) end
    end

    -- The stand-in goes: off the screen first, since closing takes a moment,
    -- and a tile or a tab of its own (no window has come for it) with it.
    -- The rule for the new window goes a moment later: without it one that
    -- has just opened would still fade in. `leaves`: it is closing by itself
    local function dismiss(slot, leaves)
        local s, rule = slot.window, slot.rule
        slot.done = true
        slot.rule = nil
        if rule then
            hl.timer(function() pcall(rule.set_enabled, rule, false) end, { timeout = 400, type = "oneshot" })
        end
        if s and s.mapped and not leaves then
            if (s.fullscreen or 0) ~= 0 then fullscreen(s, 0, 0) end
            loose(s)
            place(s, AWAY, 0)
            run(hl.dsp.window.close({ window = s }))
        end
    end

    -- the new window is seen, and has the keyboard if its stand-in had it
    local function unveil(slot, leaves)
        local new, s = slot.new, slot.window
        slot.new = nil
        unseen(function()
            if new and new.mapped then
                if slot.later then change(s, new) end
                run(hl.dsp.window.tag({ tag = "-" .. VEILED, window = new }))
                if same(hl.get_active_window(), s) then run(hl.dsp.focus({ window = new })) end
            end
            dismiss(slot, leaves)
        end)
    end

    -- the rules of a slot: the stand-in's own (it opens out of sight), and
    -- the new window's
    local function own_rule(slot)
        if slot.own then slot.own:set_enabled(false) end
        slot.own = hl.window_rule({
            match = { class = exactly(slot.class), title = exactly(slot.title .. MARK:rep(slot.n)) },
            float = true,
            no_anim = true,
            no_initial_focus = true,
            workspace = slot.workspace .. " silent",
            size = { slot.w, slot.h },
            move = { AWAY, 0 },
            suppress_event = "activate activatefocus fullscreen maximize",
        })
    end
    local function rule(slot)
        if slot.rule then slot.rule:set_enabled(false) end
        local title = exactly(slot.title)
        if slot.first ~= slot.title then title = title .. "|" .. exactly(slot.first) end
        slot.rule = hl.window_rule({
            match = { class = exactly(slot.class), title = title },
            float = true,
            -- (the old window has this too: no picture of it fades out, and
            -- the shell's plugin plays no SCRAM over it)
            no_anim = true,
            no_initial_focus = true,
            workspace = slot.workspace .. " silent",
            size = { slot.w, slot.h },
            move = { slot.x - slot.mx, slot.y - slot.my },
        })
    end

    -- an old window is going, and is still laid out: the stand-in takes over
    local function take(slot, old)
        local s = slot.window
        if not s or not s.mapped then
            slot.done = true
            return
        end
        slot.held = true
        if same(hl.get_active_window(), old) then keep_keys() end
        local ok = unseen(function()
            -- (as it stands now: you may have moved it since)
            slot.workspace = selector(old.workspace) or slot.workspace
            local x, y, w, h = old.at.x, old.at.y, old.size.x, old.size.y
            if x ~= slot.x or y ~= slot.y or w ~= slot.w or h ~= slot.h then
                slot.x, slot.y, slot.w, slot.h = x, y, w, h
                local mon = old.monitor
                if mon then slot.mx, slot.my = mon.x, mon.y end
                rule(slot)
            end
            change(old, s)
        end)
        if not ok then dismiss(slot) end
    end

    -- The new shell's window is up: into the stand-in's place, and the
    -- stand-in just over it for as long as it settles. (Behind another tab
    -- of a group, or under a fullscreen window, there is nothing to see of
    -- either.) `again`: after a config
    -- reload, which it may have opened before
    local function give(slot, new, again)
        local s = slot.window
        local seen = not s.hidden and not beneath(s)
        slot.new = new
        local ok = unseen(function()
            local there = again and s.floating and not new.floating
            if seen then run(hl.dsp.window.tag({ tag = "+" .. VEILED, window = new })) end
            -- (one that is fullscreen or in a group is drawn as no other is,
            -- the group's bar with it: it stays as it is for that moment,
            -- and they change places at the end of it)
            if seen and ((s.fullscreen or 0) ~= 0 or s.group) then
                slot.later = true
                return
            end
            if not there then change(s, new, seen) end
            if not seen then return end
            loose(s)
            fit(s, new.at.x, new.at.y, new.size.x, new.size.y)
            if new.floating then
                stack(new, s)
            else
                -- (above the tiles, under every other floating window)
                lower(s)
            end
            if new.pinned then run(hl.dsp.window.pin({ window = s, action = "enable" })) end
        end)
        if ok and seen then
            hl.timer(function()
                if slot.new then pcall(unveil, slot) end
            end, { timeout = slot.tells and math.max(SETTLE_MOST, o.settle or 0) or o.settle or SETTLE, type = "oneshot" })
        else
            unveil(slot)
        end
    end

    local function waiting(slot)
        return slot.held and not slot.done and not slot.new and slot.window and slot.window.mapped
    end
    -- the slot a window that has just opened is for: by its title, or by
    -- the one the old window opened with
    local function slot_for(w)
        if w.pid == o.pid or shells[w.pid] then return nil end
        for _, by in ipairs({ "title", "first" }) do
            for _, slot in ipairs(slots) do
                if waiting(slot) and slot.class == w.class and slot[by] == w.title then return slot end
            end
        end
    end

    function M.off()
        for _, s in ipairs(subs) do s:remove() end
        subs = {}
        for _, slot in ipairs(slots) do
            if slot.new then unveil(slot) end
            if slot.rule then slot.rule:set_enabled(false) end
            if slot.own then slot.own:set_enabled(false) end
            slot.rule, slot.own = nil, nil
        end
        veil:set_enabled(false)
        still:set_enabled(false)
        if _G.criticalityStandIns == M then _G.criticalityStandIns = nil end
    end
    -- any of the stand-ins still a window
    function M.alive()
        for _, slot in ipairs(slots) do
            if slot.window and slot.window.mapped then return true end
        end
        return false
    end
    function M.has(address)
        for _, slot in ipairs(slots) do
            if slot.new and slot.new.address == address then return true end
        end
        return false
    end
    function M.drawn(n)
        drawn[n] = true
    end
    function M.ready()
        for _, slot in ipairs(slots) do
            if not slot.done and not (slot.window and slot.window.mapped and drawn[slot.n]) then return false end
        end
        return true
    end
    function M.expect(title, how)
        for _, slot in ipairs(slots) do
            if not slot.done and (title == nil or slot.title == title or slot.first == title) then
                -- (a stand-in not up yet has to have the last word too)
                if title == nil and not slot.window then own_rule(slot) end
                rule(slot)
                if title ~= nil then slot.due = true end
                if how then slot.tells = how.tells == true end
            end
        end
    end
    function M.only(titles)
        local of = {}
        for _, t in ipairs(titles) do of[t] = true end
        for _, slot in ipairs(slots) do
            if waiting(slot) and not of[slot.title] and not of[slot.first] then unveil(slot) end
        end
    end
    function M.settled(address)
        for _, slot in ipairs(slots) do
            if slot.new and slot.new.address == address then unveil(slot) end
        end
    end
    function M.due()
        for _, slot in ipairs(slots) do
            if slot.new or (slot.due and waiting(slot)) then return true end
        end
        return false
    end
    function M.finish(ms)
        -- (one whose window is there and drawing itself goes by itself)
        local function give_up(due)
            for _, slot in ipairs(slots) do
                if not slot.done and not slot.new and (due or not slot.due) then unveil(slot) end
            end
        end
        if ms > 0 then
            hl.timer(function() pcall(give_up, false) end, { timeout = ms, type = "oneshot" })
            hl.timer(function() pcall(give_up, true) end, { timeout = ms + OVERDUE, type = "oneshot" })
        else
            give_up(true)
        end
    end

    -- the tags of the old window and its outline, for the rules that go by
    -- them and not by the title
    local function dress(slot)
        local old
        for _, w in ipairs(windows()) do
            if w.pid == slot.pid and w.address == slot.address then old = w end
        end
        if not old then return end
        for _, tag in ipairs(old.tags or {}) do
            run(hl.dsp.window.tag({ tag = "+" .. tag:gsub("%*$", ""), window = slot.window }))
        end
        local spec = shape(old)
        if spec and spec ~= shape(slot.window) then
            shapes().set("address:" .. slot.window.address, spec)
        end
    end

    -- where things stand (all new, or after a config reload in the middle)
    local all = windows()
    for _, slot in ipairs(slots) do
        local old
        for _, w in ipairs(all) do
            if w.pid == o.pid and marks(w.title) == slot.n then slot.window = w end
            if w.pid == slot.pid and w.address == slot.address then old = w end
        end
        own_rule(slot)
        if not old then
            if slot.window and (slot.window.group or not away(slot.window)) then
                slot.held = true
            else
                -- (its window went while there was none to see it)
                dismiss(slot)
            end
        end
    end
    for _, slot in ipairs(slots) do
        if not slot.done then rule(slot) end
    end
    for _, w in ipairs(all) do
        local slot = slot_for(w)
        if slot then give(slot, w, true) end
    end

    local function on(event, f)
        -- (an error in a callback would be shown as one of the config's)
        subs[#subs + 1] = hl.on(event, function(w) if w then pcall(f, w) end end)
    end
    on("window.active", function(w)
        if touched and w.pid ~= o.pid and not shells[w.pid] then touched[w.address] = true end
    end)
    -- As one of these windows is given its first place Hyprland would fit it
    -- on the screen, or put it in the group in front. It is not to: that is
    -- off from just before to just after, inside the one opening.
    local eased
    on("window.open_early", function(w)
        if w.pid ~= o.pid and not slot_for(w) then return end
        local fit, auto = hl.get_config("misc.new_float_force_onscreen"), hl.get_config("group.auto_group")
        eased = { misc = { new_float_force_onscreen = fit }, group = { auto_group = auto } }
        hl.config({ misc = { new_float_force_onscreen = 0 }, group = { auto_group = false } })
    end)
    on("window.open", function(w)
        if eased then hl.config(eased) end
        eased = nil
        if w.pid == o.pid then
            for _, slot in ipairs(slots) do
                if marks(w.title) == slot.n then
                    slot.window = w
                    dress(slot)
                end
            end
            return
        end
        local slot = slot_for(w)
        if slot then give(slot, w) end
    end)
    on("window.close", function(w)
        for _, slot in ipairs(slots) do
            if not slot.held and not slot.done and w.address == slot.address and w.pid == slot.pid then
                take(slot, w)
                return
            end
        end
        if w.pid ~= o.pid then return end
        local left = false
        for _, slot in ipairs(slots) do
            if same(slot.window, w) then
                -- (its process has gone while the new window was drawing
                -- itself: that has its place and the keyboard now)
                if slot.new then
                    if same(hl.get_active_window(), w) then keep_keys() end
                    unveil(slot, true)
                end
                slot.done = true
                slot.window = nil
                if slot.rule then slot.rule:set_enabled(false) end
                slot.rule = nil
            end
            if not slot.done or slot.window then left = true end
        end
        -- (not from inside the event it would stop listening to)
        if not left then hl.timer(function() pcall(M.off) end, { timeout = 1, type = "oneshot" }) end
    end)
    -- (whatever became of the process)
    hl.timer(function() pcall(M.off) end, { timeout = o.life, type = "oneshot" })

    _G.criticalityStandIns = M
end

return S
