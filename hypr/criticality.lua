-- hypr/criticality.lua
-- criticality.lua: what criticality-shell needs from a Hyprland Lua config
-- (Hyprland 0.57+). Your config stays yours; this only adds the shell's part:
--
--   local crit = require("criticality")
--   crit.setup({
--       keys = { dashboard = "SUPER + D", controls = false },
--   })
--
-- It binds the shell's global shortcuts (criticality:<name>) to keys, gives
-- the shell's layers their animations, and starts the shell with Hyprland.
-- The Home Manager module links this file to ~/.config/hypr/criticality.lua
-- (programs.criticality-shell.hyprland.enable); elsewhere, copy or link it
-- from the package's share/criticality-shell/hypr/.
--
-- setup() options, all optional:
--   keys       name -> key ("MODS + Key"), a list of keys, or false for none.
--              Merged over M.keys below; names are the global shortcuts, plus
--              kill, restart and restoreLock. (switcher also binds its
--              modifier's release, Alt or Ctrl, to criticality:switcherCommit.)
--   autostart  start the shell when Hyprland starts (default true). Leave it
--              false when the shell runs as a systemd service.
--   command    how to start it (default "crit-shell -d").
--   plugin     the shell's Hyprland plugin (hyprland-plugin/: the SCRAM
--              close and more): a path to its .so, or false to load neither
--              it nor hyprshapes. By default the path in
--              ~/.config/hypr/criticality-plugin.lua, which the Home
--              Manager module writes (hyprland.plugin.enable); with neither,
--              nothing is loaded. Close windows with M.close() to have it
--              play over the window before it goes.
--   hyprshapes the hyprshapes plugin (github.com/taksyon/hyprshapes: window
--              shapes): a path to its .so, or false to leave it to you, if
--              something else loads it (hyprpm, a hl.plugin.load of your
--              own: never load it twice). By default the second path in
--              that same file.

local M = {}

-- The default keys. Media, brightness and the lock also work on the lock
-- screen and repeat where that makes sense (see M.flags).
M.keys = {
    launcher         = "SUPER + SUPER_L", -- a tap of Super (on release)
    lock             = "SUPER + L",
    restoreLock      = "SUPER + ALT + L", -- start the shell if it died, then lock
    session          = "CTRL + ALT + Delete",
    sidebar          = "SUPER + N",       -- the notification log
    clearNotifs      = "CTRL + ALT + C",
    dashboard        = "SUPER + K",
    dashboardNext    = false,
    dashboardPrev    = false,
    calendar         = "SUPER + SHIFT + K", -- the full calendar
    controls         = false,
    cheatsheet       = "SUPER + Slash",
    ipcref           = false,             -- the shell's IPC calls (the cheatsheet's second page)
    switcher         = "ALT + Tab",       -- the window switcher; let go of Alt to go
    switcherBack     = "ALT + SHIFT + Tab",
    mimic            = "SUPER + Tab",     -- every workspace at once (the mimic panel)
    settings         = false,             -- the settings window
    tools            = "SUPER + G",       -- the tool rack
    apps             = "SUPER + A",       -- the apparatus rack: every app the shell has
    clipboard        = "SUPER + V",       -- the clipboard history (cliphist)
    emoji            = "SUPER + Period",
    calculator       = "XF86Calculator",
    assistant        = false,             -- the assistant plate (Claude)
    assistantWindow  = false,             -- the assistant in a window of its own
    timer            = false,             -- the timer and stopwatch plate
    stopwatch        = false,
    checklist        = false,             -- the checklist plate
    terminal         = false,             -- the dashboard's terminal tray
    editor           = false,             -- PROCEDURES, the text editor (its window)
    editorBench      = false,             -- the editor out of the assistant plate (the bench)
    symbols          = "SUPER + SHIFT + Period",
    screenshot       = { "Print", "SUPER + SHIFT + ALT + S" },
    screenshotScreen = "SUPER + Print",
    screenshotWindow = "SUPER + SHIFT + S",
    screenshotClip   = false,
    screenshotText   = false,             -- the text grab (OCR), also on the tool rack
    record           = "CTRL + ALT + R",
    recordSound      = "SUPER + ALT + R",
    recordRegion     = "SUPER + SHIFT + ALT + R",
    recordWindow     = false,             -- a window picked in the switcher (gpu-screen-recorder)
    pick             = false,             -- the pick mode: what a thing is called in the code
    brightnessUp     = "XF86MonBrightnessUp",
    brightnessDown   = "XF86MonBrightnessDown",
    mediaToggle      = { "CTRL + SUPER + Space", "XF86AudioPlay", "XF86AudioPause" },
    mediaNext        = { "CTRL + SUPER + Equal", "XF86AudioNext" },
    mediaPrev        = { "CTRL + SUPER + Minus", "XF86AudioPrev" },
    mediaStop        = { "CTRL + SUPER + Backspace", "XF86AudioStop" },
    kill             = "CTRL + SUPER + SHIFT + R",
    restart          = "CTRL + SUPER + ALT + R",
}

M.flags = {
    lock           = { locked = true },
    restoreLock    = { locked = true },
    clearNotifs    = { locked = true },
    brightnessUp   = { locked = true, repeating = true },
    brightnessDown = { locked = true, repeating = true },
    mediaToggle    = { locked = true },
    mediaNext      = { locked = true },
    mediaPrev      = { locked = true },
    mediaStop      = { locked = true },
    switcher       = { repeating = true },
    switcherBack   = { repeating = true },
    kill           = { release = true },
    restart        = { release = true },
}

-- The running shells' process IDs. Quickshell tells instances apart by
-- their config's path, and on Nix a rebuild moves that, so `crit-shell
-- kill` misses a shell started from an older build: the list goes by the
-- shell ID instead. A shell Quickshell relaunched after a crash has no
-- arguments left to match, so the list is the only way to find it; the
-- pgrep is for a shell that isn't in the list. ([q] keeps the pattern from
-- matching the shell that runs it.)
-- M.pids is the shell itself; M.all_pids the apps that run as processes of
-- their own too (shell IDs criticality-<app>, roots under apps/): they end
-- with the shell that started them, and one that did not is stopped here.
-- What asks whether the shell runs asks for the shell itself.
local function pids(id, path)
    return [[{ crit-shell list --all 2>/dev/null | awk '/Process ID:/ { p = $3 } /Shell ID: ]] .. id .. [[$/ { print p }'; ]]
        .. [[pgrep -f '[q]uickshell.*/share/criticality-shell]] .. path .. [['; } | sort -u]]
end
M.pids = pids("criticality", "( |$)")
M.all_pids = pids("criticality(-[a-z0-9-]+)?", "( |/apps/|$)")
M.running = '[ -n "$(' .. M.pids .. ')" ]'
M.stop = "kill $(" .. M.all_pids .. ") 2>/dev/null; "
    .. 'i=0; while [ -n "$(' .. M.all_pids .. ')" ] && [ $i -lt 30 ]; do sleep 0.1; i=$((i+1)); done'

-- The two plugins' paths: setup()'s `plugin` and `hyprshapes`, else the
-- Home Manager note, which returns the one, then the other (one from before
-- hyprshapes returns only the first)
M.pluginNote = (os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")) .. "/hypr/criticality-plugin.lua"

local function plugin_paths(opts)
    if opts.plugin == false and type(opts.hyprshapes) ~= "string" then return nil, nil end
    local ok, scram, shapes = pcall(dofile, M.pluginNote)
    if not ok then scram, shapes = nil, nil end
    local function pick(opt, noted)
        if opt == false then return nil end
        if type(opt) == "string" and opt ~= "" then return opt end
        return type(noted) == "string" and noted ~= "" and noted or nil
    end
    return pick(opts.plugin, scram), pick(opts.hyprshapes, shapes)
end

-- Close a window: with the plugin loaded, the SCRAM plays over it while it
-- is still in its tile and the close follows; without, a plain close.
-- `window` a selector ("address:0x...") or nil for the focused one. Also
-- from outside: hyprctl eval 'require("criticality").close()'
function M.close(window)
    local scram = hl.plugin and hl.plugin.scram
    if scram and scram.close then
        scram.close(window)
    elseif window then
        hl.dispatch(hl.dsp.window.close({ window = window }))
    else
        hl.dispatch(hl.dsp.window.close())
    end
end

-- Is one of the shell's panels out and listening for the keyboard (the
-- rack, the launcher, the control panel)? For a config that puts the special
-- workspace away on a click beside its windows: a click on a panel is one
-- too, and would take the workspace from under the window the panel is
-- about to open. Ask first, and leave it be:
--   if require("criticality").panel_out() then return end
-- (0 is a layer that takes no keys: the wallpaper, the frame at rest.)
function M.panel_out()
    for _, layer in ipairs(hl.get_layers() or {}) do
        if layer.mapped ~= false and (layer.namespace or ""):match("^criticality%-") and (layer.keyboard_interactivity or 0) ~= 0 then
            return true
        end
    end
    return false
end

-- Give windows a shape (the hyprshapes plugin, whose README has it all):
-- `match` as hl.window_rule takes it, `spec` in its shape language
-- ("rect cut:14", "cross:60%,40% cut:12", "input nodraw", ...). Hyprland's
-- own border, shadow and rounding are hidden for those windows, since the
-- plugin draws the outline itself. Returns false (and adds nothing) while
-- hyprshapes isn't loaded: at login the config is read once before any
-- plugin loads, and a rule naming hyprshapes then would be an "unknown
-- field" error. Call it after setup(), and after
-- rules of your own that set rounding, border colours or shadows.
function M.shaped_rule(match, spec)
    if not (hl.plugin and hl.plugin.hyprshapes and hl.plugin.hyprshapes.set) then return false end
    hl.window_rule({
        match = match,
        hyprshapes = spec,
        rounding = 0,
        border_color = "rgba(00000000) rgba(00000000)",
        no_shadow = true,
    })
    return true
end

-- A dispatcher for one of the shell's global shortcuts
-- How long Super may be held and still be a tap that opens the launcher
-- (ms); set it before setup().
M.tap_ms = 400

function M.shortcut(name)
    return hl.dsp.global("criticality:" .. name)
end

local function list(keys)
    if keys == false or keys == nil then return {} end
    return type(keys) == "table" and keys or { keys }
end

local function bind(keys, action, flags)
    for _, key in ipairs(list(keys)) do
        if type(key) == "string" and key:match("%S") then
            hl.unbind(key)
            hl.bind(key, action, flags)
        end
    end
end

-- The screen edges the shell has Hyprland keep clear of windows (its
-- services/Reserved.qml): reserved by the compositor so they outlast a restart
-- of the shell. A reload of this config would drop them, so the shell keeps
-- a note of them and they are put back here, as the config loads, while
-- that shell still runs.
M.edges = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/criticality-edges"

local function edges()
    local file = io.open(M.edges)
    if not file then return {} end
    local pid, all = file:read("*l"), {}
    local alive = pid and pid:match("^%d+$") and io.open("/proc/" .. pid .. "/comm")
    if alive then
        alive:close()
        for line in file:lines() do
            local name, l, t, r, b = line:match("^(%S+) (%d+) (%d+) (%d+) (%d+)$")
            if name then
                all[#all + 1] = { output = name, reserved = { left = tonumber(l), top = tonumber(t), right = tonumber(r), bottom = tonumber(b) } }
            end
        end
    end
    file:close()
    return all
end

-- give the edges back (the shell stopped for good)
function M.release_edges()
    for _, mon in ipairs(hl.get_monitors() or {}) do
        hl.monitor({ output = mon.name, reserved = 0 })
    end
    os.remove(M.edges)
end

function M.setup(opts)
    opts = opts or {}
    for _, rule in ipairs(edges()) do hl.monitor(rule) end
    -- Every load of the config names each plugin again, or Hyprland unloads
    -- it; a new path (a rebuild) swaps the old one out for it. So never ask
    -- first whether one is loaded: the read that finds it there would leave
    -- it out, Hyprland would unload it and read the config again, for ever.
    local scram, shapes = plugin_paths(opts)
    for _, path in ipairs({ scram or false, shapes or false }) do
        local found = path and io.open(path)
        if found then
            found:close()
            hl.plugin.load(path)
        end
    end
    local keys = {}
    for name, key in pairs(M.keys) do keys[name] = key end
    for name, key in pairs(opts.keys or {}) do keys[name] = key end
    local command = opts.command or "crit-shell -d"

    for name, key in pairs(keys) do
        local action
        if name == "kill" then
            action = function()
                hl.dispatch(hl.dsp.exec_cmd(M.stop))
                M.release_edges()
            end
        elseif name == "restart" then
            -- with the package's crit-shell-restart, the old shell's
            -- picture stays up until the new one is drawn (hypr/restart.sh)
            action = hl.dsp.exec_cmd("if command -v crit-shell-restart >/dev/null 2>&1; then "
                .. "crit-shell-restart " .. command .. "; else " .. M.stop .. "; " .. command .. "; fi")
        elseif name == "restoreLock" then
            -- the shortcut reaches a running shell even from an older
            -- build; a new one is locked over IPC once it's up
            action = function()
                hl.dispatch(hl.dsp.exec_cmd("if ! " .. M.running .. "; then " .. command
                    .. "; sleep 2; crit-shell ipc call lock lock; fi"))
                hl.dispatch(M.shortcut("lock"))
            end
        else
            action = M.shortcut(name)
        end
        local flags = M.flags[name]
        -- the switcher goes to the window picked when its modifier is let
        -- go: a bind on that key's release says so (it eats nothing, so
        -- the window in hand still sees the key come up)
        if name == "switcher" then
            local held = { ALT = "Alt_L", CTRL = "Control_L", CONTROL = "Control_L" }
            for _, k in ipairs(list(key)) do
                local mod = type(k) == "string" and k:match("^%s*(%a+)%s*%+") or nil
                local sym = mod and held[mod:upper()]
                if sym then
                    hl.bind(mod:upper() .. " + " .. sym, M.shortcut("switcherCommit"), { release = true, non_consuming = true, transparent = true })
                end
            end
        end
        -- a tap of Super on its own fires on release, so Super + a key
        -- doesn't open the launcher as well
        if name == "launcher" then
            for _, k in ipairs(list(key)) do
                local tap = k:gsub("%s+", ""):lower() == "super+super_l"
                if tap then
                    -- and a tap is short: Super held for a touchpad gesture
                    -- (which is no key, so Hyprland still counts the release
                    -- as a tap) is let go without the launcher. A bind on
                    -- Super going down, which eats nothing, starts the
                    -- clock; M.tap_ms after it the release no longer counts.
                    -- If that bind never fires, every release counts, as
                    -- before.
                    local long, presses = false, 0
                    hl.bind("SUPER_L", function()
                        presses = presses + 1
                        local mine = presses
                        long = false
                        hl.timer(function()
                            if presses == mine then long = true end
                        end, { timeout = M.tap_ms, type = "oneshot" })
                    end, { non_consuming = true, transparent = true })
                    local open = action
                    bind(k, function()
                        if not long then hl.dispatch(open) end
                    end, { release = true })
                else
                    bind(k, action)
                end
            end
        else
            bind(key, action, flags)
        end
    end

    -- The shell animates its own panels: Hyprland only fades the whole
    -- layer in. The shutter is a frozen copy of the screen, which has to be
    -- there at once; the exclusion zones are 1 px and never seen; the
    -- on-screen keyboard rises by itself, the doors of a shutdown or a
    -- logout shut by themselves, and the fuel map zooms out of the screen
    -- under the fingers, so a fade would only show it late. The dashboard's
    -- core is moved into a small window of its own (components/
    -- AmbientWindow.qml) made each time the dashboard comes down, as soon as
    -- it is up: faded in, the core would be dim and brighten again.
    hl.layer_rule({ match = { namespace = "^criticality-(shell|ambient|wallpaper|cheatsheet|preview|switcher|polkit)$" }, animation = "fade" })
    hl.layer_rule({ match = { namespace = "^criticality-(shutter|exclusion|osk|doors|fuelmap|core|pick)$" }, no_anim = true })

    -- The shell's windows (settings, the apps) are windows like any other.
    -- Until the shell says otherwise they float, centred, at the size they
    -- ask for. The shell itself tiles them (its windows.tile, the
    -- default): it turns this rule off over `hyprctl eval` by its global
    -- and makes its own (services/Hypr.qml, layoutLua). By class alone,
    -- so a new one needs no entry here, and every one of them gets the
    -- same rules (the shell learns their touchpad scroll factor from
    -- whichever opens first: services/Scroll.qml).
    _G.criticalityFloats = hl.window_rule({
        match = { class = "^(org\\.quickshell)$" },
        float = true,
        center = true,
    })
    -- The darkroom (the screenshot preview and its retouching desk, title
    -- "Exposure") is plates on a see-through window: its border is
    -- see-through, focused or not (two colours: one alone sets only the
    -- focused border), so no second frame is drawn round it (the border's
    -- width is kept, so it doesn't jump as it opens), and nothing is
    -- shadowed or dimmed behind the empty room round the plates.
    -- With hyprshapes, the window takes its shape from its own input region
    -- (the plates and trays: modules/shutter/Preview.qml), so the pointer
    -- reaches what is underneath the empty room, and blur stays behind the
    -- plates (the window's visible region clips it). The plates keep their
    -- own lines: hyprshapes draws nothing for it (nodraw). Without it,
    -- nothing is blurred behind it at all.
    local exposure = { class = "^(org\\.quickshell)$", title = "^(Exposure)$" }
    if not M.shaped_rule(exposure, "input nodraw") then
        hl.window_rule({
            match = exposure,
            border_color = "rgba(00000000) rgba(00000000)",
            no_blur = true,
            no_shadow = true,
        })
    end
    hl.window_rule({ match = exposure, no_dim = true })
    -- The shell's windows drawn as one cut-corner plate (the archive, the
    -- tools) tag themselves `criticality-plate` while hyprshapes draws them
    -- in their plate's shape (components/WindowShape.qml), and then lose
    -- Hyprland's own border, shadow and rounding round their box, as
    -- shaped_rule's windows do. Made here, not by the shell at run time:
    -- Hyprland re-reads a window's rules when its tags change, so it holds
    -- for a window already open and after every reload. It names no plugin
    -- field, so it is safe before hyprshapes loads; without it
    -- nothing is tagged and it never applies.
    hl.window_rule({
        match = { class = "^(org\\.quickshell)$", tag = "criticality-plate" },
        rounding = 0,
        border_color = "rgba(00000000) rgba(00000000)",
        no_shadow = true,
    })

    -- The link window (services/Links.qml): a Firefox on a profile of its
    -- own, by the app id the shell starts it with. It floats in the middle
    -- of the workspace in view, portrait, so that pages lay themselves out
    -- as for a phone. The shell puts a rule with its own size
    -- (links.width, links.height) in this one's place, by its global. A
    -- video taken out of the page is a window of the same app id, and none
    -- of this.
    _G.criticalityLinks = hl.window_rule({
        match = { class = "^(criticality-links)$", title = "negative:^(Picture.in.[Pp]icture)$" },
        float = true,
        center = true,
        size = "min(480,monitor_w*0.9) min(860,monitor_h*0.9)",
    })

    if opts.autostart ~= false then
        hl.on("hyprland.start", function()
            hl.exec_cmd(command)
        end)
    end
end

return M
