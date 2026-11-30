-- neo-tree in the style of the `K` hover card (lua/hover-card.lua).
--
-- `K` (or `i`) on a node opens an info card beside the tree. It follows the
-- cursor while open; `K` again closes it, as does leaving the tree.
--
--   ╭ 󰢱 hover-card.lua ─────────────────────╮
--   │ 󰉋 lua                                  │
--   │ 󰈙 Lua · 313 lines · 11.2 KB            │
--   │ 󰥔 Changed 2 hours ago · 15 Nov 14:03   │
--   │ ● Unsaved changes                      │
--   │  2 errors ·  1 warning                │
--   │ ────────────────────────────────────── │
--   │ 󰊢 Modified · +12 −3                    │
--   │ 󰜘 cd98a02 instalation script fix       │
--   │   Ivan · 3 days ago                    │
--   ╰ K close · ⏎ open · r rename ──────────╯
--
-- Folders show what they contain and how many of those files git sees as
-- changed. The git lines are filled in as `git` answers, like the hover card's
-- definition/references lines.
--
-- The tree's winbar holds the working tree's changes by kind (M.winbar). Its root folder and
-- branch are in the tabline above it (lua/plugins/barbar.lua).

local M = {}

local hover = require("hover-card")
local ui = require("ui")

local ns = vim.api.nvim_create_namespace("tree_card")

local MIN_WIDTH = 40
local MAX_WIDTH = 60
-- Wait for the cursor to settle before running git.
local GIT_DELAY = 120
-- Larger files are not read to count their lines.
local MAX_COUNT_BYTES = 2 * 1024 * 1024
local MAX_DIR_ENTRIES = 5000

local ICONS = {
  folder = "\u{f024b}", -- nf-md-folder
  file = "\u{f0214}", -- nf-md-file
  time = "\u{f0150}", -- nf-md-clock_outline
  link = "\u{f0339}", -- nf-md-link_variant
  unsaved = "●",
  git = "\u{f02a2}", -- nf-md-git
  commit = "\u{f0718}", -- nf-md-source_commit
  branch = "\u{e725}", -- nf-dev-git_branch
  root = "\u{f0253}", -- nf-md-folder_open
  error = "\u{f057}", -- nf-fa-times_circle
  warn = "\u{f071}", -- nf-fa-warning
  info = "\u{f05a}", -- nf-fa-info_circle
  hint = "\u{f0335}", -- nf-md-lightbulb
  clean = "\u{f00c}", -- nf-fa-check
}

local card -- { buf, win, tree_win, gen, rows, title }

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------

local function human_size(bytes)
  if bytes < 1024 then return bytes .. " B" end
  local units = { "KB", "MB", "GB" }
  local size, i = bytes / 1024, 1
  while size >= 1024 and i < #units do
    size, i = size / 1024, i + 1
  end
  return string.format("%.1f %s", size, units[i])
end

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

-- "just now" / "5 minutes ago" / "yesterday" / "3 weeks ago" / …
local function ago(sec)
  local d = os.time() - sec
  if d < 60 then return "just now" end
  if d < 3600 then return plural(math.floor(d / 60), "minute") .. " ago" end
  if d < 86400 then return plural(math.floor(d / 3600), "hour") .. " ago" end
  local days = math.floor(d / 86400)
  if days == 1 then return "yesterday" end
  if days < 14 then return days .. " days ago" end
  if days < 60 then return math.floor(days / 7) .. " weeks ago" end
  if days < 365 then return math.floor(days / 30) .. " months ago" end
  return plural(math.floor(days / 365), "year") .. " ago"
end

local function when(sec)
  local fmt = os.date("%Y", sec) == os.date("%Y") and "%d %b %H:%M" or "%d %b %Y"
  return ago(sec) .. " · " .. os.date(fmt, sec)
end

local function truncate(s, max)
  if vim.fn.strdisplaywidth(s) <= max then return s end
  return vim.fn.strcharpart(s, 0, max - 1) .. "…"
end

local function file_icon(name, is_dir)
  local ok, icon = pcall(function()
    return (require("mini.icons").get(is_dir and "directory" or "file", name))
  end)
  return ok and icon or (is_dir and ICONS.folder or ICONS.file)
end

-- "Lua" for lua/x.lua, "Text" when nothing matches.
local function filetype_name(path)
  local ft = vim.filetype.match({ filename = path })
  if not ft or ft == "" then return nil end
  return ft:sub(1, 1):upper() .. ft:sub(2)
end

---------------------------------------------------------------------------
-- Facts from disk and nvim (synchronous)
---------------------------------------------------------------------------

-- Line count, or "binary"; nil for big files.
local function count_lines(path, size)
  if size > MAX_COUNT_BYTES then return nil end
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("*a") or ""
  f:close()
  if data:sub(1, 8000):find("\0", 1, true) then return "binary" end
  local _, n = data:gsub("\n", "")
  if #data > 0 and data:sub(-1) ~= "\n" then n = n + 1 end
  return n
end

local function loaded_buffer(path)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) and vim.api.nvim_buf_get_name(b) == path then
      return b
    end
  end
end

local function dir_summary(path)
  local files, dirs, hidden, size, n = 0, 0, 0, 0, 0
  for name, kind in vim.fs.dir(path) do
    n = n + 1
    if n > MAX_DIR_ENTRIES then break end
    if name:sub(1, 1) == "." then hidden = hidden + 1 end
    if kind == "directory" then
      dirs = dirs + 1
    else
      files = files + 1
      local st = vim.uv.fs_stat(path .. "/" .. name)
      if st then size = size + st.size end
    end
  end
  local parts = {}
  if files == 0 and dirs == 0 then return "Empty folder" end
  if files > 0 then parts[#parts + 1] = plural(files, "file") end
  if dirs > 0 then parts[#parts + 1] = plural(dirs, "folder") end
  if size > 0 then parts[#parts + 1] = human_size(size) end
  local text = table.concat(parts, " · ")
  if hidden > 0 then text = text .. " (" .. hidden .. " hidden)" end
  if n > MAX_DIR_ENTRIES then text = MAX_DIR_ENTRIES .. "+ entries" end
  return text
end

local function diagnostics_row(buf)
  local counts = vim.diagnostic.count(buf)
  local S = vim.diagnostic.severity
  local row = {}
  for _, d in ipairs({
    { S.ERROR, ICONS.error, "error", "DiagnosticError" },
    { S.WARN, ICONS.warn, "warning", "DiagnosticWarn" },
    { S.INFO, ICONS.info, "info", "DiagnosticInfo" },
    { S.HINT, ICONS.hint, "hint", "DiagnosticHint" },
  }) do
    local n = counts[d[1]]
    if n and n > 0 then
      if #row > 0 then row[#row + 1] = { " · ", "Comment" } end
      local word = d[3] == "info" and (n .. " info") or plural(n, d[3])
      row[#row + 1] = { d[2] .. " " .. word, d[4] }
    end
  end
  return #row > 0 and row or nil
end

---------------------------------------------------------------------------
-- Git (asynchronous)
---------------------------------------------------------------------------

local function git(cwd, args, cb)
  local ok = pcall(vim.system, vim.list_extend({ "git", "-C", cwd, "--no-optional-locks" }, args),
    { text = true }, function(res)
      vim.schedule(function() cb(res.code == 0 and res.stdout or nil, res) end)
    end)
  if not ok then cb(nil, { code = -1 }) end
end

-- One file's `git status --porcelain` XY code as text + highlight.
local function status_text(xy)
  if xy == "??" then return "Untracked (new file)", "NeoTreeGitUntracked" end
  if xy == "!!" then return "Ignored by git", "NeoTreeGitIgnored" end
  local x, y = xy:sub(1, 1), xy:sub(2, 2)
  if x == "U" or y == "U" or xy == "AA" or xy == "DD" then return "Merge conflict", "NeoTreeGitConflict" end
  if x == "D" or y == "D" then return "Deleted", "NeoTreeGitDeleted" end
  if x == "R" then return "Renamed", "NeoTreeGitRenamed" end
  if x == "A" then return y == " " and "Added (staged)" or "Added · has unstaged edits", "NeoTreeGitAdded" end
  if x ~= " " and y == " " then return "Staged", "NeoTreeGitStaged" end
  if x ~= " " then return "Partly staged", "NeoTreeGitUnstaged" end
  return "Modified", "NeoTreeGitModified"
end

local function numstat(out)
  local add, del = 0, 0
  for a, d in (out or ""):gmatch("(%d+)%s+(%d+)") do
    add, del = add + tonumber(a), del + tonumber(d)
  end
  return add, del
end

---------------------------------------------------------------------------
-- The card window
---------------------------------------------------------------------------

local function alive()
  return card and vim.api.nvim_win_is_valid(card.win) and vim.api.nvim_buf_is_valid(card.buf)
end

-- Draw `card.rows` (a list of chunk lists; "rule" = separator line).
local function render()
  if not alive() then return end
  local width = MIN_WIDTH
  for _, row in ipairs(card.rows) do
    if row ~= "rule" then
      local w = 0
      for _, c in ipairs(row) do w = w + vim.fn.strdisplaywidth(c[1]) end
      width = math.max(width, w)
    end
  end
  width = math.min(width, MAX_WIDTH)

  local lines, marks = {}, {}
  for i, row in ipairs(card.rows) do
    if row == "rule" then
      lines[i] = string.rep("─", width)
      marks[#marks + 1] = { i - 1, 0, #lines[i], "FloatBorder" }
    else
      local text = ""
      for _, c in ipairs(row) do
        marks[#marks + 1] = { i - 1, #text, #text + #c[1], c[2] }
        text = text .. c[1]
      end
      lines[i] = text
    end
  end

  vim.bo[card.buf].modifiable = true
  vim.api.nvim_buf_set_lines(card.buf, 0, -1, false, lines)
  vim.bo[card.buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(card.buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    if m[3] > m[2] then
      vim.api.nvim_buf_set_extmark(card.buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4], priority = 200 })
    end
  end

  -- Beside the tree, the first line level with the cursor; flips to the right
  -- of a tree docked on the left.
  local tree = card.tree_win
  local pos = vim.api.nvim_win_get_position(tree)
  local cursor = vim.fn.screenpos(tree, vim.api.nvim_win_get_cursor(tree)[1], 1)
  local height = #lines
  local bottom = vim.o.lines - vim.o.cmdheight - (vim.o.laststatus > 0 and 1 or 0)
  local row = math.max(0, math.min((cursor.row > 0 and cursor.row - 2 or pos[1]), bottom - height - 2))
  local col
  if pos[2] > 0 then
    col = math.max(0, pos[2] - width - 3)
  else
    col = pos[2] + vim.api.nvim_win_get_width(tree) + 1
  end
  vim.api.nvim_win_set_config(card.win, {
    relative = "editor", row = row, col = col, width = width, height = height,
    title = card.title, title_pos = "left",
  })
end

-- Placeholder rows (`key`) that git fills in later.
local function set_row(key, chunks)
  for i, k in ipairs(card.keys) do
    if k == key then
      card.rows[i] = chunks
      render()
      return
    end
  end
end

local function drop_row(key)
  for i = #card.keys, 1, -1 do
    if card.keys[i] == key then
      table.remove(card.keys, i)
      table.remove(card.rows, i)
    end
  end
  render()
end

local function add(key, chunks)
  card.keys[#card.keys + 1] = key
  card.rows[#card.rows + 1] = chunks
end

local function pending(text)
  return { { text, "Comment" } }
end

local function fill_git(node, gen)
  local path = node.path
  local is_dir = node.type == "directory"
  local cwd = is_dir and path or vim.fs.dirname(path)
  local function current() return alive() and card.gen == gen end

  git(cwd, { "status", "--porcelain=v1", "--ignored=matching", "--", path }, function(out, res)
    if not current() then return end
    if not out then
      -- Not inside a repository: nothing more to ask git.
      set_row("git", res.code == 128 and pending(ICONS.git .. " Not in a git repository") or pending(ICONS.git .. " git unavailable"))
      drop_row("commit")
      drop_row("author")
      return
    end
    local entries = vim.split(vim.trim(out), "\n", { trimempty = true })
    local icon = { ICONS.git .. " ", "Special" }

    if is_dir then
      if #entries == 1 and entries[1]:sub(1, 2) == "!!" then
        set_row("git", { icon, { "Ignored by git", "NeoTreeGitIgnored" } })
        return
      end
      local changed, untracked = 0, 0
      for _, e in ipairs(entries) do
        local xy = e:sub(1, 2)
        if xy == "??" then untracked = untracked + 1
        elseif xy ~= "!!" then changed = changed + 1 end
      end
      if changed + untracked == 0 then
        set_row("git", { icon, { "No changes", "Comment" } })
        return
      end
      local row = { icon }
      if changed > 0 then row[#row + 1] = { plural(changed, "changed file"), "NeoTreeGitModified" } end
      if untracked > 0 then
        if changed > 0 then row[#row + 1] = { " · ", "Comment" } end
        row[#row + 1] = { untracked .. " untracked", "NeoTreeGitUntracked" }
      end
      set_row("git", row)
      return
    end

    if #entries == 0 then
      set_row("git", { icon, { "Unchanged", "Comment" } })
      return
    end
    local text, hl = status_text(entries[1]:sub(1, 2))
    set_row("git", { icon, { text, hl } })
    if entries[1]:sub(1, 2) == "??" or entries[1]:sub(1, 2) == "!!" then
      if entries[1]:sub(1, 2) == "??" then drop_row("commit"); drop_row("author") end
      return
    end
    git(cwd, { "diff", "--numstat", "HEAD", "--", path }, function(diff)
      if not current() then return end
      local a, d = numstat(diff)
      if a + d == 0 then return end
      set_row("git", {
        icon, { text, hl }, { " · ", "Comment" },
        { "+" .. a, "NeoTreeGitAdded" }, { " ", "Comment" }, { "−" .. d, "NeoTreeGitDeleted" },
      })
    end)
  end)

  git(cwd, { "log", "-1", "--format=%h%x00%s%x00%an%x00%ct", "--", path }, function(out)
    if not current() then return end
    local hash, subject, author, ts = (out or ""):match("^(%x+)%z([^%z]*)%z([^%z]*)%z(%d+)")
    if not hash then
      drop_row("commit")
      drop_row("author")
      return
    end
    set_row("commit", {
      { ICONS.commit .. " ", "Special" }, { hash .. " ", "Number" },
      { truncate(subject, MAX_WIDTH - #hash - 4), "NormalFloat" },
    })
    set_row("author", { { "  " .. author .. " · " .. ago(tonumber(ts)), "Comment" } })
  end)
end

-- (Re)build the card's rows for `node`.
local function fill(node)
  card.gen = card.gen + 1
  card.keys, card.rows = {}, {}
  local gen = card.gen

  if not node or not node.path or node.type == "message" then
    card.title = hover.title({ "Nothing here" })
    add("none", pending("Move onto a file or folder"))
    render()
    return
  end

  local path, name = node.path, node.name or vim.fs.basename(node.path)
  local is_dir = node.type == "directory"
  card.title = {
    { " " .. file_icon(name, is_dir) .. " ", "FloatTitle" },
    { truncate(name, MAX_WIDTH - 6) .. " ", "FloatTitle" },
  }

  local parent = vim.fn.fnamemodify(vim.fs.dirname(path), ":~:.")
  if parent == "" then parent = "." end
  add("where", { { ICONS.folder .. " ", "Directory" }, { truncate(parent, MAX_WIDTH - 3), "Directory" } })

  local lstat = vim.uv.fs_lstat(path)
  if lstat and lstat.type == "link" then
    local target = vim.uv.fs_readlink(path) or "?"
    local broken = not vim.uv.fs_stat(path)
    add("link", {
      { ICONS.link .. " → ", "NeoTreeSymbolicLinkTarget" },
      { truncate(target, MAX_WIDTH - 5) .. (broken and " (broken)" or ""), broken and "DiagnosticError" or "NeoTreeSymbolicLinkTarget" },
    })
  end

  local stat = vim.uv.fs_stat(path)
  if not stat then
    add("missing", { { ICONS.warn .. " Not on disk (deleted?)", "DiagnosticWarn" } })
  elseif is_dir then
    add("summary", { { ICONS.file .. " ", "Special" }, { dir_summary(path), "NormalFloat" } })
  else
    local parts = { filetype_name(path) or "Text" }
    local lines = count_lines(path, stat.size)
    if lines == "binary" then parts[1] = "Binary"
    elseif lines then parts[#parts + 1] = plural(lines, "line") end
    parts[#parts + 1] = human_size(stat.size)
    if require("bit").band(stat.mode, 73) ~= 0 then parts[#parts + 1] = "executable" end -- 0o111
    add("summary", { { ICONS.file .. " ", "Special" }, { table.concat(parts, " · "), "NormalFloat" } })
  end
  if stat then
    add("time", { { ICONS.time .. " Changed " .. when(stat.mtime.sec), "Comment" } })
  end

  if not is_dir then
    local buf = loaded_buffer(path)
    if buf then
      if vim.bo[buf].modified then
        add("unsaved", { { ICONS.unsaved .. " Unsaved changes", "NeoTreeModified" } })
      end
      local diag = diagnostics_row(buf)
      if diag then add("diagnostics", diag) end
    end
  end

  add("rule", "rule")
  add("git", pending(ICONS.git .. " Looking up git status…"))
  add("commit", pending(ICONS.commit .. " Looking up last commit…"))
  add("author", pending(""))
  render()

  vim.defer_fn(function()
    if alive() and card.gen == gen then fill_git(node, gen) end
  end, GIT_DELAY)
end

local function node_at(tree_win)
  local ok, manager = pcall(require, "neo-tree.sources.manager")
  local state = ok and manager.get_state_for_window(tree_win)
  return state and state.tree and state.tree:get_node()
end

function M.close()
  if card then
    pcall(vim.api.nvim_del_augroup_by_id, card.augroup)
    if vim.api.nvim_win_is_valid(card.win) then vim.api.nvim_win_close(card.win, true) end
    if vim.api.nvim_buf_is_valid(card.buf) then vim.api.nvim_buf_delete(card.buf, { force = true }) end
    card = nil
  end
end

-- Neo-tree command: open the card for the node under the cursor, or close it.
function M.toggle()
  if alive() then
    M.close()
    return
  end
  M.close()

  local tree_win = vim.api.nvim_get_current_win()
  local tree_buf = vim.api.nvim_get_current_buf()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor", row = 0, col = 0, width = MIN_WIDTH, height = 1,
    border = ui.border,
    style = "minimal",
    focusable = false,
    zindex = 60,
    footer = { { ui.hints({ "K close", "⏎ open", "r rename", "? keys" }), "FloatFooter" } },
    footer_pos = "left",
  })
  vim.wo[win].winhighlight = hover.WINHIGHLIGHT
  vim.wo[win].wrap = false

  card = { buf = buf, win = win, tree_win = tree_win, gen = 0, keys = {}, rows = {} }
  card.augroup = vim.api.nvim_create_augroup("TreeCard", { clear = true })

  -- Follow the cursor.
  vim.api.nvim_create_autocmd("CursorMoved", {
    group = card.augroup,
    buffer = tree_buf,
    callback = function()
      if alive() then fill(node_at(tree_win)) end
    end,
  })
  -- Leaving the tree (opening a file, <C-w>, closing it) closes the card.
  vim.api.nvim_create_autocmd({ "WinLeave", "BufLeave", "BufHidden" }, {
    group = card.augroup,
    buffer = tree_buf,
    callback = function() vim.schedule(M.close) end,
  })
  vim.api.nvim_create_autocmd({ "WinClosed", "VimResized" }, {
    group = card.augroup,
    callback = function(ev)
      if ev.event == "VimResized" then
        render()
      elseif tonumber(ev.match) == tree_win then
        vim.schedule(M.close)
      end
    end,
  })

  fill(node_at(tree_win))
end

---------------------------------------------------------------------------
-- Rules: a faint `┄` separator between a folder's subfolders and its files
---------------------------------------------------------------------------
--
--    lua
--    plugins
--   ┄┄┄┄┄┄┄┄┄┄
--    init.lua
--   │ 󰢱 ui.lua
--   │ ┄┄┄┄┄┄┄┄
--   └ 󰢱 x.lua
--
-- Virtual lines, so the cursor steps over them. Redrawn whenever neo-tree
-- rewrites the buffer (it redraws for git and diagnostics too, not only on
-- "after_render").
--
-- Faint and dashed, in the guides' color, so they part without boxing in.
M.rules = true

local rules_ns = vim.api.nvim_create_namespace("tree_card_rules")
local RULE = string.rep("┄", 256) -- cut to the group's width
local attached, queued = {}, {}

-- Index of the first file in `children` if they are folders then files.
local function split_at(children)
  local first
  for i, child in ipairs(children) do
    local dir = child.type == "directory"
    if dir and first then return nil end
    if not dir and not first then first = i end
  end
  return first and first > 1 and first or nil
end

local function draw_rules(buf)
  queued[buf] = nil
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, rules_ns, 0, -1)
  local win = vim.fn.bufwinid(buf)
  local ok, manager = pcall(require, "neo-tree.sources.manager")
  local state = ok and win ~= -1 and manager.get_state_for_window(win)
  local tree = state and state.bufnr == buf and state.tree
  if not tree then return end

  local function text_at(line)
    return (vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or ""):gsub("%s+$", "")
  end

  local function walk(parent_id)
    local children = tree:get_nodes(parent_id)
    local at = split_at(children)
    local _, line = tree:get_node(at and children[at]:get_id() or "")
    if line then
      -- The file's own indent, its `└` continued as `│` through the rule.
      local indent = vim.fn.matchstr(text_at(line), [[^[ │└]*]]):gsub("└", "│")
      -- As long as the group's longest name, not to the window's edge.
      local width = 0
      for _, child in ipairs(children) do
        local _, l = tree:get_node(child:get_id())
        if l then width = math.max(width, vim.fn.strdisplaywidth(text_at(l))) end
      end
      width = math.max(1, width - vim.fn.strdisplaywidth(indent))
      pcall(vim.api.nvim_buf_set_extmark, buf, rules_ns, line - 1, 0, {
        virt_lines = { { { indent .. RULE:sub(1, width * #"┄"), "NeoTreeIndentMarker" } } },
        virt_lines_above = true,
      })
    end
    for _, child in ipairs(children) do
      if child:has_children() and child:is_expanded() then walk(child:get_id()) end
    end
  end
  walk(nil)
end

local function queue_rules(buf)
  if queued[buf] then return end
  queued[buf] = true
  vim.schedule(function() draw_rules(buf) end)
end

local function attach_rules(buf)
  if attached[buf] then return queue_rules(buf) end
  attached[buf] = vim.api.nvim_buf_attach(buf, false, {
    on_lines = function() queue_rules(buf) end,
    on_detach = function() attached[buf] = nil end,
  })
  queue_rules(buf)
end

---------------------------------------------------------------------------
-- Winbar: the tree's title, like the card's
---------------------------------------------------------------------------

local git_info = require("git-info")

-- The working tree's changes by kind, in the tree's git colors, parted by a
-- faint " · " like the card's rows. `short` uses the tree's git marks
-- (~20 · ?18) instead of words (20 modified · 18 untracked).
local function changes(r, short)
  if not r.repo or not r.files then return {} end
  local f, parts = r.files, {}
  for _, kind in ipairs({
    { f.conflicts, "!", "conflicts", "NeoTreeGitConflict" },
    { f.staged, "●", "staged", "NeoTreeGitStaged" },
    { f.added, ui.git_icons.added, "added", "NeoTreeGitAdded" },
    { f.modified, ui.git_icons.changed, "modified", "NeoTreeGitModified" },
    { f.deleted, ui.git_icons.removed, "deleted", "NeoTreeGitDeleted" },
    { f.untracked, "?", "untracked", "NeoTreeGitUntracked" },
  }) do
    if kind[1] > 0 then
      if #parts > 0 then parts[#parts + 1] = { "Comment", " · " } end
      parts[#parts + 1] = { kind[4], short and kind[2] .. kind[1] or kind[1] .. " " .. kind[3] }
    end
  end
  if #parts == 0 then parts = { { "DiagnosticOk", ICONS.clean .. " clean" } } end
  return parts
end

function M.refresh()
  git_info.refresh()
end

-- The working tree's changes, laid on a `─` rule like a card's title on its
-- border, which parts them from the files below:
--   󰊢 3 modified · 1 deleted · 18 untracked ──────
-- or, when that does not fit the tree's width:
--   󰊢 ●1 · +2 · ~3 · ?1 ─────────────────────────
function M.winbar()
  local win = vim.g.statusline_winid
  local ok, manager = pcall(require, "neo-tree.sources.manager")
  local state = ok and manager.get_state_for_window(win)
  local root = state and state.path or vim.uv.cwd()
  local base = ui.card_bg() or "#1f1f28"
  local r = git_info.get(root)
  local width = vim.api.nvim_win_get_width(win)
  local rule = ui.hl(ui.color("FloatBorder", "fg") or ui.color("Comment", "fg") or "#54546d", base)
  local str, w
  for _, short in ipairs({ false, true }) do
    local parts = changes(r, short)
    if #parts == 0 then return rule .. string.rep("─", width) end
    table.insert(parts, 1, { "Special", ICONS.git .. " " })
    str, w = ui.line({ { parts = parts } }, base)
    if w + 2 <= width then break end
  end
  -- Exactly to the edge: an overlong winbar would be cut at its start.
  local rest = math.max(0, width - w - 2)
  return "%#NeoTreeTitleFill# " .. str .. "%#NeoTreeTitleFill# " .. rule .. string.rep("─", rest)
end

---------------------------------------------------------------------------

local function get_hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

local function set_highlights()
  local float = get_hl("NormalFloat")
  local title_bg = get_hl("FloatTitle").bg or float.bg
  vim.api.nvim_set_hl(0, "NeoTreeTitle", { link = "FloatTitle" })
  vim.api.nvim_set_hl(0, "NeoTreeTitleDim", { fg = get_hl("Comment").fg, bg = title_bg })
  vim.api.nvim_set_hl(0, "NeoTreeTitleChanged", { fg = get_hl("NeoTreeGitModified").fg, bg = title_bg })
  vim.api.nvim_set_hl(0, "NeoTreeTitleFill", { bg = float.bg })
end

function M.setup()
  local group = vim.api.nvim_create_augroup("TreeCardSetup", { clear = true })
  -- After neo-tree.lua's own ColorScheme handler, which sets the git colors.
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function() vim.schedule(set_highlights) end,
  })
  -- Not FileType: the tree's buffer gets its filetype before it is shown in
  -- its window.
  local events = require("neo-tree.events")
  events.subscribe({
    event = events.NEO_TREE_WINDOW_AFTER_OPEN,
    handler = function(args)
      if args.winid and vim.api.nvim_win_is_valid(args.winid) then
        vim.wo[args.winid].winbar = "%!v:lua.require'tree-card'.winbar()"
        if M.rules then attach_rules(vim.api.nvim_win_get_buf(args.winid)) end
      end
    end,
  })
  events.subscribe({
    event = events.AFTER_RENDER,
    handler = function(state)
      if state.bufnr and attached[state.bufnr] then queue_rules(state.bufnr) end
    end,
  })
  set_highlights()
end

return M
