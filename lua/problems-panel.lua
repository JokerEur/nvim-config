-- The Problems panel (<leader>xx): project-wide diagnostics in a Trouble split.
--
--   ╭───────────────────────────────────────────────────╮
--   │  3  5 in 4 files            s Errors · ? keys    │  winbar
--   │  main.rs  src 2                                  │
--   │ ├╴ cannot find value `foo` in this scope         │  message
--   │ │  ▏let x = foo + 1;                             │  the code, span underlined
--   │ │  12:9  rustc · E0425                           │  position, source, code
--   ╰───────────────────────────────────────────────────╯
--
-- * `s` cycles the scope: errors → errors and warnings → everything
-- * `K` the full diagnostic card, `a` code actions, `y` copy the problem
-- * while lua/workspace-diagnostics.lua is still feeding the project to the
--   language servers the winbar says so, instead of a premature "no errors"

local M = {}

local card = require("diagnostic-card")
local sev = vim.diagnostic.severity

local SCOPES = {
  { name = "Errors", min = sev.ERROR, none = "No errors" },
  { name = "Errors+Warnings", min = sev.WARN, none = "No errors or warnings" },
  { name = "All", min = sev.HINT, none = "No problems" },
}
local scope = 1

local SEVERITY_HL = {
  [sev.ERROR] = "DiagnosticError",
  [sev.WARN] = "DiagnosticWarn",
  [sev.INFO] = "DiagnosticInfo",
  [sev.HINT] = "DiagnosticHint",
}

local UNDERLINE_HL = {
  [sev.ERROR] = "DiagnosticUnderlineError",
  [sev.WARN] = "DiagnosticUnderlineWarn",
  [sev.INFO] = "DiagnosticUnderlineInfo",
  [sev.HINT] = "DiagnosticUnderlineHint",
}

local CODE_PREFIX = "▏"

-- Trouble filter for the panel: severities in the current scope.
function M.in_scope(item)
  return (item.item.severity or sev.ERROR) <= SCOPES[scope].min
end

-- Text width a side panel gives its items: panel width minus the tree guides,
-- severity icon and padding in front of the message.
local function panel_text_width(opts)
  local win = opts.win or {}
  local size = type(win.size) == "table" and win.size.width or win.size
  local width = vim.o.columns
  if (win.position == "left" or win.position == "right") and type(size) == "number" then
    width = size < 1 and math.floor(vim.o.columns * size) or size
  end
  return math.max(20, width - 10)
end

-- Word-wrap `text` to `width` display columns, appending to `out`. Words longer
-- than a line (paths, long types) are hard-split.
local function wrap(text, width, out)
  local line = ""
  for word in text:gmatch("%S+") do
    while vim.fn.strdisplaywidth(word) > width do
      if line ~= "" then
        out[#out + 1] = line
        line = ""
      end
      out[#out + 1] = vim.fn.strcharpart(word, 0, width)
      word = vim.fn.strcharpart(word, width)
    end
    if line == "" then
      line = word
    elseif vim.fn.strdisplaywidth(line) + 1 + vim.fn.strdisplaywidth(word) <= width then
      line = line .. " " .. word
    else
      out[#out + 1] = line
      line = word
    end
  end
  if line ~= "" or #out == 0 then
    out[#out + 1] = line
  end
end

-- path -> lines of files that aren't loaded (workspace-diagnostics only opened
-- them on the server). Kept for one render, so each file is read once.
local file_lines

local function source_line(d)
  local buf = d.bufnr
  if not (buf and vim.api.nvim_buf_is_valid(buf)) then return nil end
  if vim.api.nvim_buf_is_loaded(buf) then
    return vim.api.nvim_buf_get_lines(buf, d.lnum, d.lnum + 1, false)[1]
  end
  if not file_lines then
    file_lines = {}
    vim.schedule(function() file_lines = nil end)
  end
  local path = vim.api.nvim_buf_get_name(buf)
  if file_lines[path] == nil then
    local ok, lines = pcall(vim.fn.readfile, path)
    file_lines[path] = ok and lines or false
  end
  return file_lines[path] and file_lines[path][d.lnum + 1]
end

-- Byte offset `i` (0-based) moved back to the start of the character it is in.
local function char_start(s, i)
  if i >= #s then return #s end
  return i + vim.str_utf_start(s, i + 1)
end

-- The diagnostic's source line, trimmed and cut to `width`, as Trouble
-- segments: the code syntax-highlighted, the diagnostic's span underlined like
-- in the buffer. Long lines are cut so the span stays in view.
local function code_segments(d, width)
  local line = source_line(d)
  if not line or not line:find("%S") then return nil end

  local indent = #line:match("^%s*")
  local s = line:sub(indent + 1):gsub("%s+$", "")
  local scol = math.min(math.max(d.col - indent, 0), #s)
  local ecol = #s
  if (d.end_lnum or d.lnum) == d.lnum then
    ecol = math.min(math.max((d.end_col or d.col) - indent, scol), #s)
  end
  if ecol == scol and scol < #s then
    -- Zero-width span: underline the character it points at.
    ecol = char_start(s, scol + vim.str_utf_end(s, scol + 1) + 1)
  end

  width = width - vim.fn.strdisplaywidth(CODE_PREFIX)
  local from, to = 0, #s
  if vim.fn.strdisplaywidth(s) > width then
    if ecol > width - 1 then from = char_start(s, math.max(scol - 10, 0)) end
    to = char_start(s, math.min(from + width - 2, #s))
  end
  scol, ecol = math.max(scol, from), math.min(ecol, to)

  local function part(a, b)
    return (s:sub(a + 1, b):gsub("\t", "  "))
  end
  local ret = { { text = CODE_PREFIX .. (from > 0 and "…" or ""), hl = "Comment" } }
  if scol > from then ret[#ret + 1] = { text = part(from, scol), hl = "ts" } end
  if ecol > scol then ret[#ret + 1] = { text = part(scol, ecol), hl = UNDERLINE_HL[d.severity] } end
  if to > ecol then ret[#ret + 1] = { text = part(ecol, to), hl = "ts" } end
  if to < #s then ret[#ret + 1] = { text = "…", hl = "Comment" } end
  return ret
end

-- `{problem}` formatter: the message wrapped to the panel, a dim
-- "12:5  rustc · E0425" line, then the code it is about. Trouble lines up a
-- segment's "\n" continuations under the column that segment started at, so
-- only segments starting at the message column may end a line: the message and
-- the position line. The code, several segments, goes last.
function M.format(ctx)
  local width = panel_text_width(ctx.opts)
  local lines = {}
  for _, para in ipairs(vim.split(vim.trim(ctx.item.message or ""), "\n")) do
    wrap(para, width, lines)
  end
  local d = ctx.item.item
  local origin = d and card.origin(d)
  local pos = ctx.item.pos[1] .. ":" .. (ctx.item.pos[2] + 1) .. (origin and "  " .. origin or "")

  local code = d and code_segments(d, width)
  local ret = {
    { text = table.concat(lines, "\n") .. "\n", hl = "md" },
    { text = pos .. (code and "\n" or ""), hl = "Comment" },
  }
  return vim.list_extend(ret, code or {})
end

-- Winbar: what the panel shows and how much is hidden by the scope, indexing
-- progress, and the keys worth knowing.
--
--    3  5 in 4 files · 2 warnings          s Errors · ? keys
function M.winbar()
  local sc = SCOPES[scope]
  local counts = vim.diagnostic.count(nil)
  local files, shown = {}, 0
  for _, d in ipairs(vim.diagnostic.get(nil, { severity = { min = sc.min } })) do
    files[d.bufnr] = true
    shown = shown + 1
  end

  local left = {}
  local progress = require("workspace-diagnostics").progress()
  if shown == 0 and progress then
    left[#left + 1] = "%#Comment# 󰔟 Checking project…%*"
  elseif shown == 0 then
    left[#left + 1] = "%#DiagnosticOk# ✓ " .. sc.none .. "%*"
  else
    for s = sev.ERROR, sc.min do
      if (counts[s] or 0) > 0 then
        left[#left + 1] = ("%%#%s# %s %d%%*"):format(SEVERITY_HL[s], card.icon(s), counts[s])
      end
    end
    local nfiles = vim.tbl_count(files)
    left[#left + 1] = ("%%#Comment# in %d file%s%%*"):format(nfiles, nfiles > 1 and "s" or "")
  end
  if sc.min == sev.ERROR and (counts[sev.WARN] or 0) > 0 then
    local n = counts[sev.WARN]
    left[#left + 1] = ("%%#Comment# · %d warning%s%%*"):format(n, n > 1 and "s" or "")
  end
  if progress and progress.total > 0 then
    left[#left + 1] = ("%%#Comment# · indexing %d%%%%%%*"):format(math.floor(progress.done * 100 / progress.total))
  end

  return "%<" .. table.concat(left)
    .. "%=%#Comment#s %*%#Title#" .. sc.name .. "%*%#Comment# · ? keys %*"
end

local function diagnostic(ctx)
  return ctx.item and ctx.item.source == "diagnostics" and ctx.item.item or nil
end

-- Panel keys, for Trouble's `keys` (they show up in `?` with their desc).
M.actions = {
  -- The full diagnostic card: message, related locations, docs link.
  details = {
    action = function(_, ctx)
      local d = diagnostic(ctx)
      if d then card.show({ d }, { show_file = true }) end
    end,
    desc = "Problem details",
  },

  scope = {
    action = function(view)
      scope = scope % #SCOPES + 1
      view:refresh()
      vim.cmd("redrawstatus!")
    end,
    desc = "Cycle scope: errors / +warnings / all",
  },

  -- Jump to the problem and ask its language server for fixes. A file the
  -- panel only knew from workspace indexing has no server attached until it
  -- is opened, so wait for one that can do code actions.
  fix = {
    action = function(view, ctx)
      local d = diagnostic(ctx)
      if not d then return end
      view:jump(ctx.item)
      local buf = vim.api.nvim_get_current_buf()
      if #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/codeAction" }) > 0 then
        return vim.lsp.buf.code_action()
      end
      vim.notify("Waiting for the language server…", vim.log.levels.INFO)
      vim.api.nvim_create_autocmd("LspAttach", {
        buffer = buf,
        callback = function(ev)
          local client = vim.lsp.get_client_by_id(ev.data.client_id)
          if not (client and client:supports_method("textDocument/codeAction")) then return end
          vim.schedule(function()
            if vim.api.nvim_get_current_buf() == buf then vim.lsp.buf.code_action() end
          end)
          return true
        end,
      })
    end,
    desc = "Fix (code actions)",
  },

  yank = {
    action = function(_, ctx)
      local d = diagnostic(ctx)
      if not d then return end
      vim.fn.setreg("+", card.line(d))
      vim.notify("Copied problem", vim.log.levels.INFO)
    end,
    desc = "Copy problem",
  },
}

return M
