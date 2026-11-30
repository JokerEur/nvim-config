-- Finish a rename done by hand: change a struct / class / function name where
-- it is declared, and every place the old name no longer resolves gets a code
-- action (<leader>ca) that replaces it across the whole project.
--
--   struct Foo {   →   struct FooBar {           renamed by editing the text
--   let x: Foo = …     ✗ cannot find type `Foo`
--   <leader>ca     →   Rename Foo → FooBar in 7 places (3 files) [rename-fix]
--
-- * a rename is noticed by diffing the cursor line before and after an edit
--   (ciw, cw, insert mode, `.`), so the action already knows the new name;
--   it is offered both on the errors and on the renamed declaration itself
-- * without a remembered rename, errors about an unresolved name offer
--   "Rename Foo where it errors…", which asks for the new name
-- * only text a diagnostic points at, whose message names the old
--   identifier, is replaced: comments, strings and unrelated code stay as is
-- * the actions come from a tiny in-process language server, so they show up
--   next to the real server's fixes, and in the Problems panel (`a`)
-- * files that aren't open are reached through lua/workspace-diagnostics.lua;
--   the ones this edits are saved, open buffers are left for you to review
--
--   setup()   once; attaches the server next to every language server
local M = {}

local NAME = "rename-fix"
local COMMAND = "rename-fix.apply"
local MAX_RENAMES = 20
local SETTLE_MS = 600   -- quiet period after indexing before diagnostics count
local WAIT_MS = 20000   -- stop waiting for the project's diagnostics after this

local IDENT = "^[%a_][%w_]*$"
local sev = vim.diagnostic.severity

-- Phrases of "this name doesn't resolve" errors, for the action that has no
-- remembered rename to go by.
local UNRESOLVED = {
  "not found", "cannot find", "can't find", "could not find", "undefined", "undeclared",
  "not declared", "not defined", "unknown", "unresolved", "does not exist", "no member",
  "no exported member", "is not exported", "has no attribute",
}

local renames = {} -- { old, new }, most recent last
local snaps = {}   -- bufnr -> { lnum, text, lines, tick } cursor line before an edit

local function word_pattern(word)
  return "%f[%w_]" .. word .. "%f[^%w_]"
end

-- The identifier edited on a line, `old`, `new`, when the only difference
-- between the two versions of the line lies inside that one identifier.
local function word_change(before, after)
  local max = math.min(#before, #after)
  local p = 0
  while p < max and before:byte(p + 1) == after:byte(p + 1) do p = p + 1 end
  local s = 0
  while s < max - p and before:byte(#before - s) == after:byte(#after - s) do s = s + 1 end

  local function word(line)
    local a, b = p + 1, #line - s
    if line:sub(a, b):find("[^%w_]") then return nil end
    while a > 1 and line:sub(a - 1, a - 1):find("[%w_]") do a = a - 1 end
    while b < #line and line:sub(b + 1, b + 1):find("[%w_]") do b = b + 1 end
    local w = line:sub(a, b)
    return w:match(IDENT) and w or nil
  end
  local old, new = word(before), word(after)
  if old and new and old ~= new then return old, new end
end

local function remember(old, new)
  for i = #renames, 1, -1 do
    local r = renames[i]
    -- Foo → FooB, then FooB → FooBar is one rename Foo → FooBar
    if r.new == old then
      old = r.old
      table.remove(renames, i)
    elseif r.old == old then
      table.remove(renames, i)
    end
  end
  if old == new then return end -- renamed back, or undone
  renames[#renames + 1] = { old = old, new = new }
  if #renames > MAX_RENAMES then table.remove(renames, 1) end
end

-- Compare the line under the last snapshot with what it is now, then take a
-- new snapshot. CursorMoved can run before TextChanged, so every event checks
-- changedtick instead of trusting which one comes first.
local function track(buf)
  if vim.bo[buf].buftype ~= "" or buf ~= vim.api.nvim_get_current_buf() then return end
  local s = snaps[buf]
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  if s and s.tick ~= tick and vim.api.nvim_buf_line_count(buf) == s.lines then
    local text = vim.api.nvim_buf_get_lines(buf, s.lnum - 1, s.lnum, false)[1]
    if text and text ~= s.text then
      local old, new = word_change(s.text, text)
      if old then remember(old, new) end
    end
  end
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  snaps[buf] = {
    lnum = lnum,
    text = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or "",
    lines = vim.api.nvim_buf_line_count(buf),
    tick = tick,
  }
end

-- Lines of a diagnostic's buffer: from the buffer when it's loaded, from disk
-- for files workspace-diagnostics only opened on the server side.
local function buf_lines(bufnr, cache)
  if cache[bufnr] == nil then
    if vim.api.nvim_buf_is_loaded(bufnr) then
      cache[bufnr] = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    else
      local ok, lines = pcall(vim.fn.readfile, vim.api.nvim_buf_get_name(bufnr))
      cache[bufnr] = ok and lines or false
    end
  end
  return cache[bufnr] or nil
end

-- Every place `old` fails to resolve in the project: its whole-word
-- occurrences inside the range of a diagnostic whose message names it.
local function targets(old)
  local pat = word_pattern(old)
  local cache, seen, found, files = {}, {}, {}, {}
  for _, d in ipairs(vim.diagnostic.get(nil, { severity = { min = sev.WARN } })) do
    local lines = d.message:find(pat) and vim.api.nvim_buf_is_valid(d.bufnr) and buf_lines(d.bufnr, cache)
    if lines then
      local end_lnum = d.end_lnum or d.lnum
      for lnum = d.lnum, end_lnum do
        local line = lines[lnum + 1]
        if not line then break end
        local from = lnum == d.lnum and d.col or 0
        local to = lnum == end_lnum and d.end_col or #line
        -- An empty range only marks a position: look at the word around it.
        if to <= from then from, to = math.max(0, from - #old), from + #old end
        local init = from + 1
        while true do
          local s, e = line:find(pat, init)
          if not s or e > to then break end
          local key = d.bufnr .. ":" .. lnum .. ":" .. s
          if not seen[key] then
            seen[key] = true
            files[d.bufnr] = true
            found[#found + 1] = { bufnr = d.bufnr, lnum = lnum, col = s - 1 }
          end
          init = e + 1
        end
      end
    end
  end
  return found, vim.tbl_count(files)
end

-- Run `cb` once the project's diagnostics are in: workspace-diagnostics has
-- sent every file to the servers and they have stopped publishing for a bit.
local function when_project_ready(cb)
  local wd = require("workspace-diagnostics")
  wd.enable()
  if not wd.progress() then return cb() end

  vim.notify("Waiting for the project's diagnostics…", vim.log.levels.INFO)
  local start, last, done = vim.uv.now(), vim.uv.now(), false
  local au = vim.api.nvim_create_autocmd("DiagnosticChanged", {
    callback = function() last = vim.uv.now() end,
  })
  local timer = assert(vim.uv.new_timer())
  timer:start(100, 100, vim.schedule_wrap(function()
    local now = vim.uv.now()
    if done or not (now - start >= WAIT_MS or (not wd.progress() and now - last >= SETTLE_MS)) then return end
    done = true
    timer:stop()
    timer:close()
    pcall(vim.api.nvim_del_autocmd, au)
    cb()
  end))
end

local function plural(n, word)
  return n .. " " .. word .. (n == 1 and "" or "s")
end

local function apply(old, new)
  local found = targets(old)
  if #found == 0 then
    return vim.notify(("No errors mention %s"):format(old), vim.log.levels.WARN)
  end

  local by_buf = {}
  for _, t in ipairs(found) do
    by_buf[t.bufnr] = by_buf[t.bufnr] or {}
    table.insert(by_buf[t.bufnr], t)
  end

  local places, files, saved = 0, 0, 0
  for bufnr, spots in pairs(by_buf) do
    local was_loaded = vim.api.nvim_buf_is_loaded(bufnr)
    if was_loaded or pcall(vim.fn.bufload, bufnr) then
      -- Bottom-up, right to left, so earlier positions stay valid.
      table.sort(spots, function(a, b)
        return a.lnum > b.lnum or (a.lnum == b.lnum and a.col > b.col)
      end)
      local n = 0
      for _, t in ipairs(spots) do
        local line = vim.api.nvim_buf_get_lines(bufnr, t.lnum, t.lnum + 1, false)[1]
        -- The file may have changed since the diagnostic was published.
        if line and line:find(word_pattern(old), t.col + 1) == t.col + 1 then
          vim.api.nvim_buf_set_text(bufnr, t.lnum, t.col, t.lnum, t.col + #old, { new })
          n = n + 1
        end
      end
      if n > 0 then
        places, files = places + n, files + 1
        -- A buffer loaded just for this would sit hidden and unsaved.
        if not was_loaded then
          vim.api.nvim_buf_call(bufnr, function() vim.cmd("silent update") end)
          saved = saved + 1
        end
      end
    end
  end

  local msg = ("Renamed %s → %s in %s (%s)"):format(old, new, plural(places, "place"), plural(files, "file"))
  if saved > 0 then msg = msg .. (", saved %d not open"):format(saved) end
  vim.notify(msg, vim.log.levels.INFO)
end

vim.lsp.commands[COMMAND] = function(command)
  local old, new = command.arguments[1], command.arguments[2]
  local function run(name)
    if not name or name == "" or name == old then return end
    if not name:match(IDENT) then
      return vim.notify(("Not an identifier: %s"):format(name), vim.log.levels.ERROR)
    end
    remember(old, name)
    when_project_ready(function() apply(old, name) end)
  end
  if new then return run(new) end
  vim.ui.input({ prompt = ("Rename %s to: "):format(old), default = old }, run)
end

-- The identifier around byte column `col` of `line`.
local function word_at(line, col)
  local a, b = col + 1, col
  while a > 1 and line:sub(a - 1, a - 1):find("[%w_]") do a = a - 1 end
  while b < #line and line:sub(b + 1, b + 1):find("[%w_]") do b = b + 1 end
  local w = line:sub(a, b)
  return w:match(IDENT) and w or nil
end

-- The name an "unresolved name" error is about: an identifier in its range
-- that its message mentions.
local function unresolved_name(d, lines)
  if d.severity ~= sev.ERROR then return nil end
  local msg = d.message:lower()
  local unresolved = vim.iter(UNRESOLVED):any(function(p) return msg:find(p, 1, true) ~= nil end)
  local line = unresolved and lines[d.lnum + 1]
  if not line then return nil end
  local to = (d.end_lnum or d.lnum) == d.lnum and d.end_col or #line
  if to <= d.col then return word_at(line, d.col) end
  for w in line:sub(d.col + 1, to):gmatch("[%a_][%w_]*") do
    if d.message:find(word_pattern(w)) then return w end
  end
end

local function code_actions(params)
  local bufnr = vim.uri_to_bufnr(params.textDocument.uri)
  local row, col = params.range.start.line, params.range.start.character
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local cursor_word = word_at(lines[row + 1] or "", col)
  local diags = vim.diagnostic.get(bufnr, { lnum = row })

  local wd = require("workspace-diagnostics")
  local actions, offered = {}, {}
  local function offer(old, new)
    if offered[old] then return end
    offered[old] = true
    -- Start feeding the project to the servers now, so the count is complete
    -- by the time the action runs (it waits for that anyway).
    wd.enable()
    local found, files = targets(old)
    local indexing = wd.progress() ~= nil
    if #found == 0 and not indexing then return end
    local where = indexing and "across the project"
      or ("in %s (%s)"):format(plural(#found, "place"), plural(files, "file"))
    local title = new and ("Rename %s → %s %s"):format(old, new, where)
      or ("Rename %s where it errors, %s…"):format(old, where)
    actions[#actions + 1] = {
      title = title,
      kind = "quickfix",
      command = { title = title, command = COMMAND, arguments = { old, new } },
    }
  end

  for i = #renames, 1, -1 do
    local r = renames[i]
    local here = cursor_word == r.new or cursor_word == r.old
      or vim.iter(diags):any(function(d) return d.message:find(word_pattern(r.old)) ~= nil end)
    if here then offer(r.old, r.new) end
  end
  for _, d in ipairs(diags) do
    local name = unresolved_name(d, lines)
    if name then offer(name, nil) end
  end
  return actions
end

-- An in-process language server that only answers textDocument/codeAction.
local function server(dispatchers)
  local closing, id = false, 0
  return {
    request = function(method, params, callback, notify_reply)
      id = id + 1
      if method == "initialize" then
        callback(nil, { capabilities = { codeActionProvider = true, positionEncoding = "utf-8" } })
      elseif method == "textDocument/codeAction" then
        local ok, result = pcall(code_actions, params)
        callback(nil, ok and result or {})
      else
        callback(nil, vim.NIL)
      end
      if notify_reply then notify_reply(id) end
      return true, id
    end,
    notify = function(method)
      if method == "exit" then dispatchers.on_exit(0, 15) end
      return true
    end,
    is_closing = function() return closing end,
    terminate = function() closing = true end,
  }
end

function M.setup()
  local group = vim.api.nvim_create_augroup(NAME, { clear = true })
  vim.api.nvim_create_autocmd({ "BufEnter", "CursorMoved", "TextChanged", "InsertLeave" }, {
    group = group,
    callback = function(ev) track(ev.buf) end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev) snaps[ev.buf] = nil end,
  })
  vim.api.nvim_create_autocmd("LspAttach", {
    group = group,
    callback = function(ev)
      local client = vim.lsp.get_client_by_id(ev.data.client_id)
      if not client or client.name == NAME or client.name == "copilot" then return end
      vim.schedule(function()
        if not vim.api.nvim_buf_is_valid(ev.buf) then return end
        vim.lsp.start({ name = NAME, cmd = server }, {
          bufnr = ev.buf,
          reuse_client = function(c) return c.name == NAME end,
        })
      end)
    end,
  })
end

return M
