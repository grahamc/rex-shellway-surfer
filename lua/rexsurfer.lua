-- rexsurfer: open a distraction pane on the left of a busy terminal.
--
-- In ~/.config/rex/init.lua, for the palette actions:
--
--   require("rexsurfer").setup{}
--
-- For the automatic pane, keep the watcher running:
--
--   rex do /path/to/rexsurfer-watch.lua --all
--
-- See README.md for the options.

local M = {}

-- The Nix package replaces these with store paths.
local PACKAGED_RUNNER = "@runner@"
local PACKAGED_MPV = "@mpv@"

local TERMINAL = "com.superlogical.terminal"
local SHELL_FLAVOR = "com.superlogical.terminal.shell"

local HOME = os.getenv("HOME") or ""

M.defaults = {
  -- The program for the pane, as a list. When nil, the game runs, or the
  -- video plays if video is set.
  command = nil,
  -- A video file to play in the pane in place of the game.
  video = nil,
  -- The game program. Found automatically when nil.
  runner = nil,
  -- The mpv program. Found on PATH when nil.
  mpv = nil,
  -- The share of the width that the pane gets, from 0 to 1.
  ratio = 0.4,
  -- Seconds a program must be busy before the pane opens.
  delay = 3,
  -- Seconds to keep the pane after the program stops being busy.
  linger = 0,
  -- The label of the pane.
  label = "rexsurfer",
  -- When set, only programs that report one of these app names count, such as
  -- { "claude-code", "cargo" }.
  apps = nil,
  -- Also treat OSC 9;4 progress reports as busy.
  progress = true,
  -- Where the pause flag lives.
  state_dir = nil,
  -- The palette category of the actions.
  category = "Surfer",
  -- Open the pane only when an app is attached to the session.
  require_app = true,
  -- Let the game play its "you win" finale before the pane closes. Only the
  -- game has one, so this is ignored when command or video is set.
  finale = true,
  -- Seconds to wait for the finale before closing the pane anyway.
  finale_timeout = 8,
}

-- The game plays its finale when this is typed into its pane.
M.FINALE_TOKEN = "\29rexsurfer:win\29"

local OPTIONS = {}
for _, k in ipairs({
  "command", "video", "runner", "mpv", "ratio", "delay", "linger",
  "label", "apps", "progress", "state_dir", "category", "require_app",
  "finale", "finale_timeout",
}) do
  OPTIONS[k] = true
end

---------------------------------------------------------------------------
-- Configuration
---------------------------------------------------------------------------

local function file_exists(p)
  local f = io.open(p, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local function script_dir()
  -- Plain Lua names a file chunk "@path"; Rex names it "path".
  local src = debug.getinfo(1, "S").source:gsub("^@", "")
  return src:match("^(/.*)/[^/]*$")
end

-- Returns a full configuration from the options, with defaults filled in.
function M.config(opts)
  opts = opts or {}
  local cfg = {}
  for k, v in pairs(M.defaults) do
    cfg[k] = v
  end
  for k, v in pairs(opts) do
    if not OPTIONS[k] then
      error("rexsurfer: unknown option " .. tostring(k), 2)
    end
    cfg[k] = v
  end
  if type(cfg.ratio) ~= "number" or cfg.ratio <= 0 or cfg.ratio >= 1 then
    error("rexsurfer: ratio must be between 0 and 1", 2)
  end
  if not cfg.state_dir then
    local xdg = os.getenv("XDG_STATE_HOME")
    if not xdg or xdg == "" then
      xdg = HOME .. "/.local/state"
    end
    cfg.state_dir = xdg .. "/rexsurfer"
  end
  if not cfg.runner then
    if PACKAGED_RUNNER:sub(1, 1) ~= "@" then
      cfg.runner = PACKAGED_RUNNER
    else
      local dir = script_dir()
      local dev = dir and (dir .. "/../bin/rexsurfer-runner")
      if dev and file_exists(dev) then
        cfg.runner = dev
      else
        cfg.runner = "rexsurfer-runner"
      end
    end
  end
  if not cfg.mpv then
    if PACKAGED_MPV:sub(1, 1) ~= "@" then
      cfg.mpv = PACKAGED_MPV
    else
      cfg.mpv = "mpv"
    end
  end
  if type(cfg.apps) == "table" then
    local set = {}
    for _, a in ipairs(cfg.apps) do
      set[a] = true
    end
    cfg.app_set = set
  end
  return cfg
end

-- Returns the argv for the pane.
function M.command(cfg)
  if cfg.command then
    return cfg.command
  end
  if cfg.video then
    return {
      cfg.mpv,
      "--vo=tct",
      "--really-quiet",
      "--loop-file=inf",
      "--no-audio",
      "--no-terminal=no",
      cfg.video,
    }
  end
  return { cfg.runner }
end

---------------------------------------------------------------------------
-- Pause flag
---------------------------------------------------------------------------

local function pause_file(cfg)
  return cfg.state_dir .. "/paused"
end

function M.paused(cfg)
  return file_exists(pause_file(cfg))
end

function M.set_paused(cfg, paused)
  if paused then
    os.execute("mkdir -p '" .. cfg.state_dir:gsub("'", "'\\''") .. "'")
    local f = assert(io.open(pause_file(cfg), "w"))
    f:write("paused\n")
    f:close()
  else
    os.remove(pause_file(cfg))
  end
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

-- Finds the window and layer that hold a block.
function M.find_block(view, block_id)
  for _, w in ipairs((view and view.windows) or {}) do
    for li, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == block_id then
          return w, layer, li, b
        end
      end
    end
  end
  return nil
end

-- Returns whether a block is drawn in its session: it is in the active window,
-- its layer is not minimized, and no other block is zoomed over it.
--
-- The server can't know which session an app shows or whether the app is in
-- front, so this is only what the session itself says.
function M.visible(view, block_id)
  local w, layer = M.find_block(view, block_id)
  if not w then
    return false, "not placed"
  end
  if view.active_window_id and w.window_id ~= view.active_window_id then
    return false, "not the active window"
  end
  if layer.state == "minimized" then
    return false, "minimized"
  end
  local zoom = w.zoomed_block_id or w.tiled_zoomed_block_id
  if zoom and zoom ~= block_id then
    return false, "another block is zoomed"
  end
  return true
end

-- Returns whether an app (not a script or the CLI) is attached to the
-- session and connected.
function M.watched(clients)
  for _, c in ipairs((clients and clients.clients) or {}) do
    local kind = c.info and c.info.kind
    local state = c.connection_state
    if (kind == nil or kind == "app") and state ~= "lost" then
      return true
    end
  end
  return false
end

-- Returns the IDs of the blocks with the label in a session.
function M.labeled(view, label)
  local out = {}
  for _, w in ipairs((view and view.windows) or {}) do
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.label == label then
          out[#out + 1] = b.block_id
        end
      end
    end
  end
  return out
end

-- Opens the pane on the left of a block. Returns the new block's ID, or nil
-- and an error message.
local opens = 0

function M.open(cfg, session_id, anchor_id)
  opens = opens + 1
  local r, err = rex.call("session.new_split", {
    -- Rex may retry a slow call. The key makes a retry return the first
    -- pane rather than make another.
    idempotency_key = string.format("rexsurfer:%s:%d:%d", tostring(anchor_id), os.time(), opens),
    session_id = session_id,
    anchor_id = anchor_id,
    direction = "horizontal",
    side = "before",
    ratio = cfg.ratio,
    focus = false,
    layout = {
      block = {
        flavor = SHELL_FLAVOR,
        label = cfg.label,
        options = { command = M.command(cfg), shell = "none" },
      },
    },
  })
  if not r then
    return nil, err
  end
  local id = r.block_ids and r.block_ids[1]
  if not id then
    return nil, "new_split made no block"
  end
  return id
end

function M.close(session_id, block_id)
  return rex.call("block.close", { session_id = session_id, block_id = block_id })
end

-- Returns whether the pane runs the game, which has a finale.
function M.has_finale(cfg)
  return cfg.finale and not cfg.command and not cfg.video
end

-- Asks the game in a pane to play its finale and exit.
function M.finish(session_id, block_id)
  return rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "write",
    args = { data = M.FINALE_TOKEN },
  })
end

---------------------------------------------------------------------------
-- Busy tracking
---------------------------------------------------------------------------

-- A tracker keeps the busy state of each terminal from the events Rex sends.
-- It calls nothing; the watcher acts on what it returns.
local Tracker = {}
Tracker.__index = Tracker

function M.tracker(cfg)
  return setmetatable({ cfg = cfg, blocks = {} }, Tracker)
end

function Tracker:get(block_id, session_id)
  local t = self.blocks[block_id]
  if not t then
    t = { session_id = session_id, records = {}, progress = false }
    self.blocks[block_id] = t
  end
  if session_id then
    t.session_id = session_id
  end
  return t
end

function Tracker:busy(block_id)
  local t = self.blocks[block_id]
  if not t then
    return false
  end
  if t.progress then
    return true
  end
  for _, state in pairs(t.records) do
    if state == "working" then
      return true
    end
  end
  return false
end

function Tracker:counts(record)
  local set = self.cfg.app_set
  if not set then
    return true
  end
  local app = record and (record.effective_app or record.app)
  return app ~= nil and set[app] == true
end

function Tracker:status_changed(block_id, session_id, ev)
  local t = self:get(block_id, session_id)
  local id = ev.id or ""
  if ev.record and self:counts(ev.record) then
    t.records[id] = ev.record.state
  else
    t.records[id] = nil
  end
end

function Tracker:status_removed(block_id, session_id, ev)
  local t = self:get(block_id, session_id)
  for _, id in ipairs(ev.ids or {}) do
    t.records[id] = nil
    -- Removing a record removes its children.
    local prefix = id .. "/"
    for k in pairs(t.records) do
      if id == "" or k:sub(1, #prefix) == prefix then
        t.records[k] = nil
      end
    end
  end
end

function Tracker:progress_report(block_id, session_id, ev)
  if not self.cfg.progress or self.cfg.app_set then
    return
  end
  local t = self:get(block_id, session_id)
  t.progress = ev.state == "set" or ev.state == "indeterminate"
end

function Tracker:reset(block_id)
  local t = self.blocks[block_id]
  if t then
    t.records = {}
    t.progress = false
  end
end

function Tracker:forget(block_id)
  self.blocks[block_id] = nil
end

---------------------------------------------------------------------------
-- Watcher, for rex do
---------------------------------------------------------------------------

function M.watch(opts)
  local cfg = M.config(opts)
  local tracker = M.tracker(cfg)
  -- busy block ID -> { surfer, timer, close_timer, dismissed }
  local panes = {}
  -- surfer block ID -> busy block ID
  local owner_of = {}
  -- surfer block ID -> busy block ID, for panes playing their finale
  local finishing = {}

  local function log(...)
    if rex.log then
      rex.log(...)
    end
  end

  local function pane(block_id)
    local p = panes[block_id]
    if not p then
      p = {}
      panes[block_id] = p
    end
    return p
  end

  local function cancel(t)
    if t and t:active() then
      t:cancel()
    end
  end

  local function close_surfer(block_id)
    local p = panes[block_id]
    if not p or not p.surfer then
      return
    end
    local t = tracker.blocks[block_id]
    local surfer = p.surfer
    local session_id = t and t.session_id
    p.surfer = nil
    owner_of[surfer] = nil
    if M.has_finale(cfg) and M.finish(session_id, surfer) then
      -- The game exits after its finale, which closes the pane. Close it
      -- anyway if that takes too long.
      finishing[surfer] = block_id
      p.finishing = surfer
      rex.after(cfg.finale_timeout, function()
        if finishing[surfer] then
          M.close(session_id, surfer)
        end
      end)
      return
    end
    local _, err = M.close(session_id, surfer)
    if err then
      log("rexsurfer: cannot close " .. surfer .. ": " .. tostring(err))
    end
  end

  -- Opens the pane if the block is visible. Returns false when it isn't.
  local function open_checked(block_id, session_id)
    local view = rex.session.view({ session_id = session_id })
    if not view or not M.visible(view, block_id) then
      return false
    end
    if cfg.require_app then
      local clients = rex.session.list_clients({ session_id = session_id })
      if not M.watched(clients) then
        return false
      end
    end
    return M.open(cfg, session_id, block_id)
  end

  local function try_open(block_id)
    local p = pane(block_id)
    local t = tracker.blocks[block_id]
    -- A call to Rex lets other handlers run while it waits, so mark the
    -- pane as opening before the first call.
    if p.surfer or p.opening or p.finishing or p.dismissed or not t
      or not tracker:busy(block_id) then
      return
    end
    if p.timer and p.timer:active() then
      return
    end
    if M.paused(cfg) then
      return
    end
    p.opening = true
    local id, err = open_checked(block_id, t.session_id)
    p.opening = false
    if id == false then
      return
    end
    if not tracker:busy(block_id) or panes[block_id] ~= p then
      -- It stopped being busy, or closed, while the pane opened.
      if id then
        M.close(t.session_id, id)
      end
      return
    end
    if not id then
      log("rexsurfer: cannot open the pane: " .. tostring(err))
      p.dismissed = true
      return
    end
    p.surfer = id
    owner_of[id] = block_id
  end

  local function update(block_id)
    if owner_of[block_id] then
      return
    end
    local p = pane(block_id)
    if tracker:busy(block_id) then
      cancel(p.close_timer)
      p.close_timer = nil
      if not p.surfer and not p.dismissed and not (p.timer and p.timer:active()) then
        p.timer = rex.after(cfg.delay, function()
          p.timer = nil
          try_open(block_id)
        end)
      end
    else
      cancel(p.timer)
      p.timer = nil
      p.dismissed = false
      if p.surfer and not (p.close_timer and p.close_timer:active()) then
        if cfg.linger > 0 then
          p.close_timer = rex.after(cfg.linger, function()
            p.close_timer = nil
            if not tracker:busy(block_id) then
              close_surfer(block_id)
            end
          end)
        else
          close_surfer(block_id)
        end
      end
    end
  end

  -- Try again for the busy blocks of a session when its layout or its
  -- clients change, such as when the busy block's tab becomes active.
  local function recheck(session_id)
    for block_id, t in pairs(tracker.blocks) do
      if t.session_id == session_id and tracker:busy(block_id) then
        try_open(block_id)
      end
    end
  end

  rex.on("terminal.program_status_changed", function(ctx, ev)
    if owner_of[ctx.block_id] then
      return
    end
    tracker:status_changed(ctx.block_id, ctx.session_id, ev)
    update(ctx.block_id)
  end)

  rex.on("terminal.program_status_removed", function(ctx, ev)
    if owner_of[ctx.block_id] then
      return
    end
    tracker:status_removed(ctx.block_id, ctx.session_id, ev)
    update(ctx.block_id)
  end)

  rex.on("terminal.progress_report", function(ctx, ev)
    if owner_of[ctx.block_id] then
      return
    end
    tracker:progress_report(ctx.block_id, ctx.session_id, ev)
    update(ctx.block_id)
  end)

  rex.on("terminal.child_exited", function(ctx)
    if owner_of[ctx.block_id] or not tracker.blocks[ctx.block_id] then
      return
    end
    tracker:reset(ctx.block_id)
    update(ctx.block_id)
  end)

  rex.on("block_closed", function(_, ev)
    local id = ev.block_id
    if finishing[id] then
      -- A finale ended. If the program got busy again meanwhile, open a
      -- new pane.
      local busy = finishing[id]
      finishing[id] = nil
      local p = panes[busy]
      if p then
        p.finishing = nil
        update(busy)
      end
      return
    end
    local owner = owner_of[id]
    if owner then
      -- Someone closed the pane. Leave it closed until the program stops
      -- being busy.
      owner_of[id] = nil
      local p = panes[owner]
      if p then
        p.surfer = nil
        p.dismissed = true
      end
      return
    end
    if panes[id] then
      local p = panes[id]
      cancel(p.timer)
      cancel(p.close_timer)
      close_surfer(id)
      panes[id] = nil
    end
    tracker:forget(id)
  end)

  for _, name in ipairs({ "session_view_changed", "client_connected", "client_connection_changed" }) do
    rex.on(name, function(ctx)
      if ctx.session_id then
        recheck(ctx.session_id)
      end
    end)
  end

  rex.on("session_destroyed", function(_, ev)
    for block_id, t in pairs(tracker.blocks) do
      if t.session_id == ev.session_id then
        local p = panes[block_id]
        if p then
          cancel(p.timer)
          cancel(p.close_timer)
          if p.surfer then
            owner_of[p.surfer] = nil
          end
        end
        panes[block_id] = nil
        tracker:forget(block_id)
      end
    end
  end)
end

---------------------------------------------------------------------------
-- Palette actions, for init.lua
---------------------------------------------------------------------------

function M.setup(opts)
  local cfg = M.config(opts)
  local category = cfg.category

  rex.action({
    name = "surfer_open",
    title = "Surfer: Open Pane",
    description = "Open the distraction pane on the left of the focused pane.",
    category = category,
    keywords = "surfer runner game video distraction split",
    run = function(ctx)
      local id, err = M.open(cfg, ctx.session_id, ctx.block_id)
      if not id then
        error("cannot open the pane: " .. tostring(err), 0)
      end
      return { block_id = id }
    end,
  })

  rex.action({
    name = "surfer_close",
    title = "Surfer: Close Panes",
    description = "Close the distraction panes in this session.",
    category = category,
    keywords = "surfer runner game video distraction close",
    run = function(ctx)
      local view = rex.session.view({ session_id = ctx.session_id })
      local n = 0
      for _, id in ipairs(M.labeled(view, cfg.label)) do
        if M.close(ctx.session_id, id) then
          n = n + 1
        end
      end
      return { closed = n }
    end,
  })

  rex.action({
    name = "surfer_toggle_auto",
    title = "Surfer: Turn Automatic Pane On or Off",
    description = "Stop or start opening the pane when a program is busy.",
    category = category,
    keywords = "surfer runner auto pause resume",
    run = function()
      local paused = not M.paused(cfg)
      M.set_paused(cfg, paused)
      return { paused = paused }
    end,
  })

  return M
end

return M
