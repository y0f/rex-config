-- My personal Rex config. Edit the settings below for your own projects.
-- Reload after edits: rex config check && rex config reload
--
-- Projects
--   Cmd+Shift+O  open repo/worktree session     Cmd+Shift+A  open all repos
--   Cmd+Shift+W  close project (stops dev, ends session)
-- Claude
--   Cmd+Shift+N  new Claude tab in this project, Claude started
-- Dev
--   Cmd+Shift+R  start dev        Cmd+Shift+.  stop dev        Cmd+Shift+U  restart dev
--   Cmd+Shift+K  scripts/ci-local.sh in a split
-- Other
--   Cmd+Shift+S  ssh to a server  Cmd+D / Cmd+Shift+D  split right / down
--   Cmd+Shift+H  homeserver: terminal left (ssh typed), live server stats right
--   Cmd+Shift+M  pair phone (QR)
--
-- Session per repo, every pane starts in the repo root:
--   claude  `claude` typed, press Enter to start. Quitting it leaves the shell.
--   dev     the repo's processes, typed at the prompt. Start dev runs all
--           but the "manual" ones; press Enter in their pane to start those.
--   shell   free shell

local HOME = os.getenv("HOME")
local SHELL = "com.superlogical.terminal.shell"
local TERM = "com.superlogical.terminal"
local SHELLS = { zsh = true, login = true }

------------------------------------------------------------------------
-- Settings

local WORK = HOME .. "/code" -- repos live here, worktrees in WORK/worktrees
local CLAUDE = "claude"

-- name = folder in WORK, title = session name in the sidebar, in sidebar order.
-- claude = Claude command for that project; default is CLAUDE.
local REPOS = {
  { name = "web", title = "Web" },
  { name = "api", title = "API" },
}

-- Dev processes per repo, run from the repo root. A worktree named
-- "<repo>-..." uses those of its repo.
-- layout: "grid" = 2x2 (four panes), "main" = first pane left, the rest stacked right.
local DEV = {
  web = {
    layout = "main",
    { label = "dev :3000", cmd = "pnpm dev", ports = { 3000 } },
    { label = "tests", cmd = "pnpm test --watch", manual = true },
  },
  api = {
    layout = "main",
    { label = "serve :8000", cmd = "php artisan serve", ports = { 8000 } },
    { label = "queue", cmd = "php artisan queue:work" },
    { label = "schedule (manual)", cmd = "php artisan schedule:work", manual = true },
  },
}

-- An extra tab per repo: api = { label = "docs", pane = { label = "docs", cmd = "pnpm docs" } }
local EXTRA = {}

-- Hosts from ~/.ssh/config.
local SERVERS = {
  { id = "homeserver", title = "homeserver" },
  { id = "staging", title = "staging" },
}

------------------------------------------------------------------------
-- Panes

-- A shell in dir. Its command is typed on the first prompt by ~/.zshrc,
-- which asks the prefill action below (also after a Rex restart).
local function pane(dir, label)
  return rex.layout.block{ flavor = SHELL, options = { cwd = dir }, label = label }
end

-- A pane that runs cmd and keeps a shell afterwards.
local function running(dir, label, cmd)
  return rex.layout.block{ flavor = SHELL, label = label,
    options = { cwd = dir, command = { "/bin/zsh", "-lic", cmd .. "; exec zsh -l" } } }
end

local function cols(a, b, r) return rex.layout.horizontal(r or 0.5, a, b) end
local function rows(a, b, r) return rex.layout.vertical(r or 0.5, a, b) end

local function dev_layout(spec, root)
  local p = {}
  for i, s in ipairs(spec) do p[i] = pane(root, s.label) end
  if #p == 1 then return p[1] end
  if spec.layout == "grid" and #p == 4 then
    return cols(rows(p[1], p[2]), rows(p[3], p[4]))
  end
  local right = p[#p]
  for i = #p - 1, 2, -1 do right = rows(p[i], right, 1 / (#p - i + 1)) end
  return cols(p[1], right)
end

------------------------------------------------------------------------
-- Projects: repos plus worktrees.

local function exists(path)
  local r = rex.exec({ "test", "-e", path })
  return r and r.ok
end

-- The repo whose dev processes a project uses.
local function kind_of(name)
  if DEV[name] or EXTRA[name] then return name end
  for repo in pairs(DEV) do
    if name:sub(1, #repo + 1) == repo .. "-" then return repo end
  end
end

local function projects()
  local list = {}
  for _, r in ipairs(REPOS) do
    table.insert(list, { name = r.name, title = r.title, dir = WORK .. "/" .. r.name, claude = r.claude })
  end
  local r = rex.exec({ "find", WORK .. "/worktrees",
    "-mindepth", "1", "-maxdepth", "1", "-type", "d" })
  for dir in ((r and r.stdout) or ""):gmatch("[^\n]+") do
    table.insert(list, { name = dir:match("([^/]+)$"), title = dir:match("([^/]+)$"), dir = dir, worktree = true })
  end
  return list
end

local function project_named(name)
  for _, p in ipairs(projects()) do
    if p.name == name or p.title == name then return p end
  end
end

local function windows_for(name, dir)
  local kind = kind_of(name)
  local wins = { { window_label = "claude", layout = pane(dir, "claude") } }
  if DEV[kind] then table.insert(wins, { window_label = "dev", layout = dev_layout(DEV[kind], dir) }) end
  local x = EXTRA[kind]
  if x then table.insert(wins, { window_label = x.label, layout = pane(dir, x.pane.label) }) end
  table.insert(wins, { window_label = "shell", layout = pane(dir, "shell") })
  return wins
end

------------------------------------------------------------------------
-- Sessions and blocks

local function sessions()
  local res = rex.call("session.list")
  return (res and res.sessions) or {}
end

local function find_session(label)
  for _, s in ipairs(sessions()) do
    if s.label == label then return s.session_id end
  end
end

local function session_label(sid)
  for _, s in ipairs(sessions()) do
    if s.session_id == sid then return s.label end
  end
end

local function show(sid)
  pcall(rex.client.queue, "session.select", { session_id = sid })
end

local function ensure_session(name, dir, title)
  title = title or name
  local sid = find_session(title)
  if sid then return sid end
  local res, err = rex.call("session.create", { label = title, initial_windows = windows_for(name, dir) })
  if err then error(err, 0) end
  rex.call("session.attach", { session_id = res.session_id })
  rex.call("session.focus_window", { session_id = res.session_id,
    window_id = res.initial_windows[1].window_id })
  return res.session_id
end

-- The project of the focused session (or the one named by args.session).
local function project_for(ctx, args)
  local label = (args and args.session) or (ctx.session_id and session_label(ctx.session_id))
  local p = label and project_named(label)
  if not p then error("Focus a repo or worktree session first.", 0) end
  local sid = find_session(label)
  rex.call("session.attach", { session_id = sid })
  return p, sid
end

local function blocks_by_label(sid)
  local res = rex.call("session.list_blocks", { session_id = sid })
  local map = {}
  for _, b in ipairs((res and res.blocks) or {}) do
    if b.label and b.label ~= "" then map[b.label] = b.block_id end
  end
  return map
end

local function term_call(sid, bid, method, args)
  return rex.call(TERM .. "." .. method, { session_id = sid, block_id = bid, args = args })
end

-- True when the pane sits at its shell prompt (nothing running).
local function idle(sid, bid)
  local p = term_call(sid, bid, "process", {})
  local fg = p and p.foreground
  return fg == nil or SHELLS[fg.name] == true
end

-- Sessions that are a remote shell: every pane gets the ssh line.
local SSH_SESSIONS = { Homeserver = "ssh homeserver" }

-- The command for a pane, by its label: "claude" panes get Claude (unless
-- Rex is resuming a Claude session there), dev panes their DEV command.
local function command_for(block_id)
  for _, sess in ipairs(sessions()) do
    local ssh = SSH_SESSIONS[sess.label]
    if ssh then
      rex.call("session.attach", { session_id = sess.session_id })
      local res = rex.call("session.list_blocks", { session_id = sess.session_id })
      for _, b in ipairs((res and res.blocks) or {}) do
        if b.block_id == block_id then return ssh end
      end
    end
    local p = project_named(sess.label)
    if p then
      rex.call("session.attach", { session_id = sess.session_id })
      for label, bid in pairs(blocks_by_label(sess.session_id)) do
        if bid == block_id then
          if label == "claude" then
            local r = term_call(sess.session_id, bid, "program_resume_records", {})
            if r and r.records and #r.records > 0 then return nil end
            return p.claude or CLAUDE
          end
          local kind = kind_of(p.name)
          for _, d in ipairs(DEV[kind] or {}) do
            if d.label == label then return d.cmd end
          end
          local x = EXTRA[kind]
          if x and x.pane.label == label then return x.pane.cmd end
          return nil
        end
      end
    end
  end
end

rex.action{ name = "prefill", title = "Pane Command (for ~/.zshrc)", category = "Work",
  args = { block = "string" },
  run = function(ctx, args) return command_for(args.block) or "" end }

local function port_in_use(port)
  local r = rex.exec({ "lsof", "-nP", "-iTCP:" .. port, "-sTCP:LISTEN", "-t" })
  return r and r.ok and (r.stdout or "") ~= ""
end

local function dev_spec(p)
  local spec = DEV[kind_of(p.name)]
  if not spec then error(p.name .. " has no dev processes.", 0) end
  return spec
end

------------------------------------------------------------------------
-- Dev control

local function dev_up(ctx, args)
  local p, sid = project_for(ctx, args)
  local spec, blocks = dev_spec(p), blocks_by_label(sid)
  local started, notes = 0, {}
  for _, s in ipairs(spec) do
    local bid = blocks[s.label]
    if not bid then
      table.insert(notes, s.label .. ": pane closed (reopen the project)")
    elseif not s.manual and idle(sid, bid) then
      local busy
      for _, port in ipairs(s.ports or {}) do
        if port_in_use(port) then busy = port end
      end
      if busy then
        table.insert(notes, s.label .. ": port " .. busy .. " already in use, not started")
      else
        term_call(sid, bid, "write", { data = "\21" .. s.cmd .. "\r" })
        started = started + 1
      end
    end
  end
  if #notes > 0 then error("Started " .. started .. ". " .. table.concat(notes, "; "), 0) end
  return { started = started }
end

local function dev_down(ctx, args)
  local p, sid = project_for(ctx, args)
  local spec, blocks = dev_spec(p), blocks_by_label(sid)
  local stopped = 0
  for _, s in ipairs(spec) do
    local bid = blocks[s.label]
    if bid and not idle(sid, bid) then
      term_call(sid, bid, "write", { data = "\3" })
      stopped = stopped + 1
    end
  end
  -- Wait (max ~8 s) until every pane is back at its prompt.
  for _ = 1, 16 do
    local all = true
    for _, s in ipairs(spec) do
      local bid = blocks[s.label]
      if bid and not idle(sid, bid) then all = false end
    end
    if all then break end
    rex.exec({ "sleep", "0.5" })
  end
  return { stopped = stopped }
end

rex.action{ name = "dev_up", title = "Dev: Start", category = "Work",
  keywords = "dev start run servers", args = { session = "string?" }, run = dev_up }

rex.action{ name = "dev_down", title = "Dev: Stop", category = "Work",
  keywords = "dev stop kill servers", args = { session = "string?" }, run = dev_down }

rex.action{ name = "dev_restart", title = "Dev: Restart", category = "Work",
  keywords = "dev restart reload servers", args = { session = "string?" },
  run = function(ctx, args) dev_down(ctx, args); return dev_up(ctx, args) end }

------------------------------------------------------------------------
-- Projects

rex.action{
  name = "open_project", title = "Open Work Project", category = "Work",
  args = { name = "string", dir = "string?" },
  run = function(ctx, args)
    local p = project_named(args.name) or (args.dir and { name = args.name, dir = args.dir })
    if not p then error("Unknown project: " .. args.name, 0) end
    if not exists(p.dir) then error("Folder is gone: " .. p.dir, 0) end
    local sid = ensure_session(p.name, p.dir, p.title)
    show(sid)
    return { session_id = sid }
  end,
}

rex.action{
  name = "pick_project", title = "Open Work Project…", category = "Work",
  keywords = "project repo worktree",
  run = function(ctx)
    local open = {}
    for _, s in ipairs(sessions()) do open[s.label] = true end
    local items, by_id = {}, {}
    for _, p in ipairs(projects()) do
      by_id[p.name] = p
      table.insert(items, { id = p.name, title = p.title,
        subtitle = (open[p.title] and "open · " or "") .. (p.worktree and "worktree · " or "") .. p.dir,
        icon = p.worktree and "arrow.triangle.branch" or "folder" })
    end
    local id = rex.ui.pick{ title = "Open project", placeholder = "Repo or worktree", items = items }
    if id then return rex.invoke("open_project", { name = id, dir = by_id[id].dir }) end
  end,
}

rex.action{
  name = "open_all", title = "Open All Work Repos", category = "Work",
  run = function(ctx)
    local first
    for _, r in ipairs(REPOS) do
      local sid = ensure_session(r.name, WORK .. "/" .. r.name, r.title)
      first = first or sid
    end
    show(first)
  end,
}

-- Reopen the standard tabs a project session is missing (matched by tab name).
rex.action{
  name = "restore_tabs", title = "Restore Project Tabs", category = "Work",
  keywords = "reopen missing tabs", args = { session = "string?" },
  run = function(ctx, args)
    local p, sid = project_for(ctx, args)
    local view = rex.call("session.view", { session_id = sid })
    local have, added = {}, 0
    for _, w in ipairs((view and view.windows) or {}) do have[w.label or ""] = true end
    for _, w in ipairs(windows_for(p.name, p.dir)) do
      if not have[w.window_label] then
        rex.session.new_window{ session_id = sid, window_label = w.window_label, layout = w.layout }
        added = added + 1
      end
    end
    return { added = added }
  end,
}

-- Stop dev processes, then end the session (Claude panes included).
rex.action{
  name = "close_project", title = "Close Project", category = "Work",
  keywords = "close end kill session project worktree",
  run = function(ctx)
    local label = ctx.session_id and session_label(ctx.session_id)
    if not label then error("Focus a session first.", 0) end
    local yes = rex.ui.pick{ title = "Close " .. label .. "?",
      placeholder = "Stops its dev processes and Claude sessions",
      items = { { id = "yes", title = "Close " .. label, icon = "xmark.circle" },
                { id = "no", title = "Cancel" } } }
    if yes ~= "yes" then return end
    local p = project_named(label)
    if p and DEV[kind_of(p.name)] then pcall(dev_down, ctx, { session = label }) end
    rex.exec({ "rex", "kill", ctx.session_id })
  end,
}

------------------------------------------------------------------------
-- Claude

rex.action{
  name = "new_claude", title = "New Claude Tab", category = "Work",
  keywords = "claude agent new tab", args = { session = "string?" },
  run = function(ctx, args)
    local p, sid = project_for(ctx, args)
    local view = rex.call("session.view", { session_id = sid })
    local n = 1
    for _, w in ipairs((view and view.windows) or {}) do
      if (w.label or ""):match("^claude") then n = n + 1 end
    end
    local label = n == 1 and "claude" or ("claude " .. n)
    rex.session.new_window{ session_id = sid, window_label = label, layout = running(p.dir, label, p.claude or CLAUDE) }
  end,
}

------------------------------------------------------------------------
-- Local CI

rex.action{
  name = "ci_local", title = "Run Local CI", category = "Work",
  keywords = "ci test phpunit pint checks",
  run = function(ctx)
    local p, sid = project_for(ctx)
    if not exists(p.dir .. "/scripts/ci-local.sh") then error("No scripts/ci-local.sh in " .. p.name, 0) end
    rex.session.new_split{ session_id = sid, direction = "vertical", side = "after",
      layout = running(p.dir, "ci", "scripts/ci-local.sh") }
  end,
}

------------------------------------------------------------------------
-- Servers

rex.action{
  name = "ssh_server", title = "SSH to Server…", category = "Work",
  keywords = "ssh server",
  run = function(ctx)
    local items = {}
    for _, s in ipairs(SERVERS) do
      table.insert(items, { id = s.id, title = s.title, subtitle = s.subtitle or s.id, icon = "server.rack" })
    end
    local id = rex.ui.pick{ title = "SSH to", placeholder = "Server", items = items }
    if not id then return end
    local sid = find_session("servers")
    if not sid then
      local res, err = rex.call("session.create", { label = "servers" })
      if err then error(err, 0) end
      sid = res.session_id
    end
    rex.call("session.attach", { session_id = sid })
    local label = id
    rex.session.new_window{ session_id = sid, window_label = label,
      layout = rex.layout.block{ flavor = SHELL, label = label,
        options = { cwd = HOME, command = { "ssh", id } } } }
    show(sid)
  end,
}

------------------------------------------------------------------------
-- Homeserver: terminal left (ssh typed), live server stats right.

local function homeserver_layout()
  return cols(pane(HOME, "shell"),
    running(HOME, "stats", HOME .. "/.config/rex/homeserver-stats.sh"), 0.6)
end

rex.action{
  name = "homeserver", title = "Open Homeserver", category = "Work",
  keywords = "homeserver server stats ci ssh",
  run = function(ctx)
    local sid = find_session("Homeserver")
    if not sid then
      local res, err = rex.call("session.create", { label = "Homeserver",
        initial_windows = { { window_label = "homeserver", layout = homeserver_layout() } } })
      if err then error(err, 0) end
      sid = res.session_id
    end
    show(sid)
    return { session_id = sid }
  end,
}

------------------------------------------------------------------------
-- Keys

rex.bind("cmd+shift+o", "pick_project")
rex.bind("cmd+shift+a", "open_all")
rex.bind("cmd+shift+w", "close_project")
rex.bind("cmd+shift+n", "new_claude")
rex.bind("cmd+shift+r", "dev_up")
rex.bind("cmd+shift+.", "dev_down")
rex.bind("cmd+shift+u", "dev_restart")
rex.bind("cmd+shift+k", "ci_local")
rex.bind("cmd+shift+s", "ssh_server")
rex.bind("cmd+shift+h", "homeserver")
rex.bind("cmd+shift+m", "client.pair_device")
rex.bind("cmd+d", "pane.split", { direction = "right" })
rex.bind("cmd+shift+d", "pane.split", { direction = "down" })
