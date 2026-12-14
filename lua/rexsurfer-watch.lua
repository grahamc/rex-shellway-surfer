-- Open the rexsurfer pane next to busy terminals. Keep it running:
--
--   rex do rexsurfer-watch.lua --all
--
-- Pass options as arguments, such as delay=5, or as JSON with --args.

-- The Nix package replaces this with the path of rexsurfer.lua.
local module = "@module@"

local opts = {}
for k, v in pairs(rex.args or {}) do
  opts[k] = v
end

local M
if module:sub(1, 1) == "@" then
  -- rex do puts the script's directory on package.path.
  M = require("rexsurfer")
else
  M = dofile(module)
end
M.watch(opts)
