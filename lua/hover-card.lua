-- Richer LSP hover for `K`.
--
-- On top of the server's documentation the card shows:
--   * which server(s) answered, in the title; empty answers from servers that
--     have nothing to say (linters, AI completion, …) are dropped instead of
--     showing up as blank "# name" sections
--   * where the symbol is defined (this file / another file + line)
--   * how many references it has, and in how many files
-- The hovered symbol is highlighted in the code while the card is open.
--
-- The card only scrolls once focused: press `K` again to jump into it
-- (scroll, yank, `gx` on links); `q` or <Esc> closes it. Until then the mouse
-- wheel passes through to the code underneath.

local M = {}

local ns = vim.api.nvim_create_namespace("hover_card")
local symbol_ns = vim.api.nvim_create_namespace("hover_card_symbol")
local FOCUS_ID = "hover_card"

local MAX_WIDTH = 90
local MIN_WIDTH = 40
local MAX_HEIGHT = 30
local WINHIGHLIGHT = "Normal:NormalFloat,FloatBorder:FloatBorder"
local DEF_ICON = "\u{f0a43}" -- nf-md-map_marker_radius
local REF_ICON = "\u{f0339}" -- nf-md-link_variant

-- The open hover window for the current buffer, if any.
local function current_hover()
  local win = vim.b.lsp_floating_preview
  if win and vim.api.nvim_win_is_valid(win) and vim.w[win][FOCUS_ID] then
    return win
  end
end

local function position_params(win)
  return function(client)
    return vim.lsp.util.make_position_params(win, client.offset_encoding)
  end
end

local function has_text(lines)
  for _, l in ipairs(lines) do
    if l:match("%S") then return true end
  end
  return false
end

-- Markdown lines from LSP hover/documentation contents, or nil when empty.
-- Plaintext is fenced so it shows verbatim instead of being read as markdown.
local function markdown_lines(contents)
  local lines
  if type(contents) == "table" and contents.kind == "plaintext" then
    lines = vim.split(contents.value or "", "\n", { trimempty = true })
    if #lines > 0 then
      table.insert(lines, 1, "```text")
      lines[#lines + 1] = "```"
    end
  else
    lines = vim.lsp.util.convert_input_to_markdown_lines(contents)
  end
  return has_text(lines) and lines or nil
end

-- " lua_ls · copilot " in the title on the left.
local function title(names)
  return { { " " .. table.concat(names, " · ") .. " ", "FloatTitle" } }
end

-- Shared with the completion docs card (lua/completion-card.lua).
M.MAX_WIDTH = MAX_WIDTH
M.MAX_HEIGHT = MAX_HEIGHT
M.WINHIGHLIGHT = WINHIGHLIGHT
M.markdown_lines = markdown_lines
M.title = title

local function first_location(result)
  if type(result) ~= "table" or vim.tbl_isempty(result) then return nil end
  local loc = vim.islist(result) and result[1] or result
  local uri = loc.targetUri or loc.uri
  local range = loc.targetSelectionRange or loc.range
  if uri and range then return uri, range end
end

-- "Defined here" / "Defined in this file, line 42" / "Defined in src/x.rs:42"
local function definition_text(bufnr, cursor_row, results)
  for _, res in pairs(results) do
    local uri, range = first_location(res.result)
    if uri and range then
      local line = range.start.line + 1
      if vim.uri_to_bufnr(uri) == bufnr then
        if range.start.line == cursor_row then return "Defined here" end
        return "Defined in this file, line " .. line
      end
      local path = vim.fn.fnamemodify(vim.uri_to_fname(uri), ":~:.")
      return string.format("Defined in %s:%d", path, line)
    end
  end
end

local function references_text(results)
  local n, files = 0, {}
  for _, res in pairs(results) do
    if type(res.result) == "table" then
      for _, loc in ipairs(res.result) do
        n = n + 1
        files[loc.uri] = true
      end
    end
  end
  if n == 0 then return "No references" end
  local nfiles = vim.tbl_count(files)
  local text = n .. (n == 1 and " reference" or " references")
  if nfiles > 1 then text = text .. " in " .. nfiles .. " files" end
  return text
end

-- Grow the card so lines added after it opened are visible (text wraps).
local function fit_height(win)
  local needed = vim.api.nvim_win_text_height(win, {}).all
  vim.api.nvim_win_set_config(win, { height = math.min(needed, MAX_HEIGHT) })
end

local function set_line(fbuf, row, chunks)
  local text = ""
  for _, c in ipairs(chunks) do text = text .. c[1] end
  vim.bo[fbuf].modifiable = true
  vim.api.nvim_buf_set_lines(fbuf, row, row + 1, false, { text })
  vim.bo[fbuf].modifiable = false
  local col = 0
  for _, c in ipairs(chunks) do
    vim.api.nvim_buf_set_extmark(fbuf, ns, row, col, {
      end_col = col + #c[1], hl_group = c[2], priority = 200,
    })
    col = col + #c[1]
  end
end

-- Append the "where is it defined / how often is it used" section and fill it
-- in as the servers answer.
local function add_symbol_info(bufnr, win, cursor_row, fbuf, fwin)
  local wants = {}
  for _, m in ipairs({ "textDocument/definition", "textDocument/references" }) do
    if #vim.lsp.get_clients({ bufnr = bufnr, method = m }) > 0 then wants[m] = true end
  end
  if vim.tbl_isempty(wants) then return end

  local width = vim.api.nvim_win_get_width(fwin)
  local first = vim.api.nvim_buf_line_count(fbuf)
  local rows, placeholders = {}, { string.rep("─", width) }
  if wants["textDocument/definition"] then
    placeholders[#placeholders + 1] = DEF_ICON .. " Looking up definition…"
    rows.def = first + #placeholders - 1
  end
  if wants["textDocument/references"] then
    placeholders[#placeholders + 1] = REF_ICON .. " Counting references…"
    rows.refs = first + #placeholders - 1
  end

  vim.bo[fbuf].modifiable = true
  vim.api.nvim_buf_set_lines(fbuf, first, first, false, placeholders)
  vim.bo[fbuf].modifiable = false
  vim.api.nvim_buf_set_extmark(fbuf, ns, first, 0, {
    end_col = #placeholders[1], hl_group = "FloatBorder", priority = 200,
  })
  for _, row in pairs(rows) do
    vim.api.nvim_buf_set_extmark(fbuf, ns, row, 0, {
      end_row = row + 1, hl_group = "Comment", priority = 200,
    })
  end
  fit_height(fwin)

  local function alive()
    return vim.api.nvim_win_is_valid(fwin) and vim.api.nvim_buf_is_valid(fbuf)
  end

  if rows.def then
    vim.lsp.buf_request_all(bufnr, "textDocument/definition", position_params(win), function(results)
      vim.schedule(function()
        if not alive() then return end
        local text = definition_text(bufnr, cursor_row, results)
        vim.api.nvim_buf_clear_namespace(fbuf, ns, rows.def, rows.def + 1)
        set_line(fbuf, rows.def, text
          and { { DEF_ICON .. " ", "Directory" }, { text, "Directory" } }
          or { { DEF_ICON .. " No definition found", "Comment" } })
        fit_height(fwin)
      end)
    end)
  end

  if rows.refs then
    vim.lsp.buf_request_all(bufnr, "textDocument/references", function(client)
      local params = vim.lsp.util.make_position_params(win, client.offset_encoding)
      params.context = { includeDeclaration = false }
      return params
    end, function(results)
      vim.schedule(function()
        if not alive() then return end
        vim.api.nvim_buf_clear_namespace(fbuf, ns, rows.refs, rows.refs + 1)
        set_line(fbuf, rows.refs, { { REF_ICON .. " ", "Special" }, { references_text(results), "Special" } })
        fit_height(fwin)
      end)
    end)
  end
end

-- Highlight the hovered symbol in the code until the card closes.
local function highlight_symbol(bufnr, fwin, hits)
  for _, h in ipairs(hits) do
    local range, enc = h.result.range, h.client.offset_encoding
    if range then
      local s = vim.lsp.util._get_line_byte_from_position(bufnr, range.start, enc)
      local e = vim.lsp.util._get_line_byte_from_position(bufnr, range["end"], enc)
      vim.hl.range(bufnr, symbol_ns, "LspReferenceTarget",
        { range.start.line, s }, { range["end"].line, e }, { priority = vim.hl.priorities.user })
      break
    end
  end
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(fwin),
    once = true,
    callback = function()
      if vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, symbol_ns, 0, -1)
      end
    end,
  })
end

function M.open()
  -- Second press: jump into the card that is already open.
  local open = current_hover()
  if open then
    vim.api.nvim_set_current_win(open)
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)

  vim.lsp.buf_request_all(bufnr, "textDocument/hover", position_params(win), function(results)
    vim.schedule(function()
      -- Slow server: the user has moved on, don't pop up somewhere else.
      if vim.api.nvim_get_current_buf() ~= bufnr
        or not vim.deep_equal(vim.api.nvim_win_get_cursor(win), cursor) then
        return
      end

      local hits = {}
      for client_id, res in pairs(results) do
        local client = vim.lsp.get_client_by_id(client_id)
        local lines = client and not res.err and res.result and markdown_lines(res.result.contents)
        if lines then
          hits[#hits + 1] = { client = client, result = res.result, lines = lines }
        end
      end
      if #hits == 0 then
        vim.notify("No information available", vim.log.levels.INFO)
        return
      end
      table.sort(hits, function(a, b) return a.client.name < b.client.name end)

      local contents, names, seen = {}, {}, {}
      for _, h in ipairs(hits) do
        local key = table.concat(h.lines, "\n")
        if not seen[key] then
          seen[key] = true
          if #contents > 0 then
            vim.list_extend(contents, { "---", "*" .. h.client.name .. "*", "" })
          end
          vim.list_extend(contents, h.lines)
          names[#names + 1] = h.client.name
        end
      end

      local fbuf, fwin = vim.lsp.util.open_floating_preview(contents, "markdown", {
        border = require("ui").border,
        focus_id = FOCUS_ID,
        max_width = MAX_WIDTH,
        max_height = MAX_HEIGHT,
        title = title(names),
        title_pos = "left",
        -- No BufLeave: focusing the card leaves the code buffer.
        close_events = { "CursorMoved", "InsertEnter" },
      })
      vim.wo[fwin].linebreak = true
      -- Room for the definition/references lines.
      if vim.api.nvim_win_get_width(fwin) < MIN_WIDTH then
        vim.api.nvim_win_set_config(fwin, { width = MIN_WIDTH })
      end
      vim.wo[fwin].winhighlight = WINHIGHLIGHT
      -- Unfocused, the card ignores the mouse (the wheel scrolls the code);
      -- once `K` focuses it, it takes the mouse so it can be scrolled.
      vim.api.nvim_win_set_config(fwin, { mouse = false })
      vim.api.nvim_create_autocmd("WinEnter", {
        buffer = fbuf,
        once = true,
        callback = function()
          vim.api.nvim_win_set_config(fwin, { mouse = true })
        end,
      })
      for _, key in ipairs({ "q", "<Esc>", "K" }) do
        vim.keymap.set("n", key, "<cmd>close<cr>", { buffer = fbuf, nowait = true, desc = "Close hover" })
      end

      highlight_symbol(bufnr, fwin, hits)
      add_symbol_info(bufnr, win, cursor[1] - 1, fbuf, fwin)
    end)
  end)
end

return M
