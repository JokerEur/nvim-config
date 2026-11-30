-- The cursor line's diagnostics, drawn as virtual lines right under it and
-- hung off the column the first one starts at:
--
--   vim.lsp.buf_get_clients = function(bufnr)        ●
--   ├╴  Duplicate field `buf_get_clients`.     Lua Diagnostics · duplicate-set-field
--   ╰╴  Undefined global `foo`.                Lua Diagnostics · undefined-global
--
-- * every message sits on a faint tint of its severity color, the rail is the
--   same color faded, and the origin (source · code) is dim text after it
-- * long messages wrap to the window instead of running off the edge; when the
--   column is too far right the block moves to the left edge to make room
-- * only diagnostics that START on the cursor line, so the block always sits
--   right under the cursor (a range spanning many lines would otherwise draw
--   it far away); hidden in insert mode so it doesn't jump around while typing
--
--   setup()   once; draws on cursor/diagnostic changes
--   toggle()  show/hide, returns the new state
local M = {}

local ui = require("ui")
local card = require("diagnostic-card")
local sev = vim.diagnostic.severity

local ns = vim.api.nvim_create_namespace("diagnostic-lines")
local group = vim.api.nvim_create_augroup("diagnostic-lines", { clear = true })

-- Narrowest a wrapped message may get before the block moves to column 0.
local MIN_TEXT = 40

local NAMES = { [sev.ERROR] = "Error", [sev.WARN] = "Warn", [sev.INFO] = "Info", [sev.HINT] = "Hint" }

local enabled = true
local last = { buf = nil, row = nil }

local function set_highlights()
  local normal_fg = ui.color("Normal", "fg") or "#dcd7ba"
  local bg = ui.color("Normal", "bg")
  for _, name in pairs(NAMES) do
    local fg = ui.color("Diagnostic" .. name, "fg") or normal_fg
    -- Transparent editor: no surface to tint, plain colored text instead.
    local tint = bg and ui.blend(fg, bg, 0.12) or nil
    vim.api.nvim_set_hl(0, "DiagnosticLine" .. name, { fg = fg, bg = tint })
    vim.api.nvim_set_hl(0, "DiagnosticLine" .. name .. "Icon", { fg = fg, bg = tint, bold = true })
    vim.api.nvim_set_hl(0, "DiagnosticLine" .. name .. "Rail", { fg = bg and ui.blend(fg, bg, 0.55) or fg })
    -- The end-of-line dots: a bare colored dot, not one in a filled box.
    vim.api.nvim_set_hl(0, "DiagnosticVirtualText" .. name, { fg = fg })
  end
  vim.api.nvim_set_hl(0, "DiagnosticLineOrigin", {
    fg = bg and ui.blend(normal_fg, bg, 0.45) or ui.color("Comment", "fg"),
    italic = true,
  })
end

-- Split `text` into lines no wider than `width` display cells, breaking at
-- spaces where possible and keeping the message's own line breaks.
local function wrap(text, width)
  local out = {}
  for _, para in ipairs(vim.split(text, "\n", { plain = true })) do
    local line = ""
    for word in para:gmatch("%S+") do
      while vim.fn.strdisplaywidth(word) > width do
        if line ~= "" then
          out[#out + 1] = line
          line = ""
        end
        local cut = vim.fn.strcharpart(word, 0, width)
        out[#out + 1] = cut
        word = word:sub(#cut + 1)
      end
      if line == "" then
        line = word
      elseif vim.fn.strdisplaywidth(line .. " " .. word) <= width then
        line = line .. " " .. word
      else
        out[#out + 1] = line
        line = word
      end
    end
    if line ~= "" or #out == 0 then out[#out + 1] = line end
  end
  return out
end

local function line_diagnostics(bufnr, row)
  local diags = vim.diagnostic.get(bufnr, { lnum = row })
  table.sort(diags, function(a, b)
    if a.severity ~= b.severity then return a.severity < b.severity end
    return a.col < b.col
  end)
  return diags
end

-- Virtual lines for `diags` (all on `row` of the current window's buffer).
local function build(bufnr, row, diags)
  local win = vim.api.nvim_get_current_win()
  local textoff = vim.fn.getwininfo(win)[1].textoff
  local room = vim.api.nvim_win_get_width(win) - textoff - 1

  local col = diags[1].col
  for _, d in ipairs(diags) do col = math.min(col, d.col) end
  local text = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ""
  local indent = vim.fn.strdisplaywidth(text:sub(1, col))

  -- Rail (2) + " icon " (3) before the message, one pad cell after it.
  local overhead = 2 + 3 + 1
  if room - indent - overhead < MIN_TEXT then indent = 0 end
  local width = math.max(room - indent - overhead, 10)
  local pad = string.rep(" ", indent)

  local lines = {}
  for i, d in ipairs(diags) do
    local name = NAMES[d.severity] or "Error"
    local hl, rail_hl = "DiagnosticLine" .. name, "DiagnosticLine" .. name .. "Rail"
    local final = i == #diags
    local body = wrap(vim.trim(d.message), width)

    -- Every row of a message is padded to the same width so the tint reads as
    -- one block rather than ragged strips.
    local block = 0
    for _, l in ipairs(body) do block = math.max(block, vim.fn.strdisplaywidth(l)) end

    local origin = card.origin(d)
    for j, l in ipairs(body) do
      local rail = j == 1 and (final and "╰╴" or "├╴") or (final and "  " or "│ ")
      local fill = string.rep(" ", block - vim.fn.strdisplaywidth(l))
      local chunks = {
        { pad .. rail, rail_hl },
        { " " .. (j == 1 and card.icon(d.severity) or " ") .. " ", hl .. "Icon" },
        { l .. fill .. " ", hl },
      }
      if j == #body and origin then
        local used = indent + overhead + block
        if used + 2 + vim.fn.strdisplaywidth(origin) <= room then
          chunks[#chunks + 1] = { "  " .. origin, "DiagnosticLineOrigin" }
          origin = nil
        end
      end
      lines[#lines + 1] = chunks
    end
    -- No room beside the message: the origin gets a line of its own.
    if origin then
      lines[#lines + 1] = {
        { pad .. (final and "  " or "│ "), rail_hl },
        { "   " .. origin, "DiagnosticLineOrigin" },
      }
    end
  end
  return lines
end

local function clear()
  if last.buf and vim.api.nvim_buf_is_valid(last.buf) then
    vim.api.nvim_buf_clear_namespace(last.buf, ns, 0, -1)
  end
  last.buf, last.row = nil, nil
end

-- Draw the block for the cursor line. Without `force`, does nothing while the
-- cursor stays on the same line.
function M.refresh(force)
  local bufnr = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  if not force and bufnr == last.buf and row == last.row then return end
  clear()

  if not enabled or vim.bo[bufnr].buftype ~= "" or not vim.diagnostic.is_enabled({ bufnr = bufnr }) then return end
  if vim.api.nvim_get_mode().mode:find("^[iR]") then return end

  last.buf, last.row = bufnr, row
  local diags = line_diagnostics(bufnr, row)
  if #diags == 0 then return end
  vim.api.nvim_buf_set_extmark(bufnr, ns, row, 0, {
    virt_lines = build(bufnr, row, diags),
    strict = false,
  })
end

function M.toggle()
  enabled = not enabled
  M.refresh(true)
  return enabled
end

function M.setup()
  set_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
  vim.api.nvim_create_autocmd("CursorMoved", {
    group = group,
    callback = function() M.refresh(false) end,
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "WinResized", "VimResized", "InsertLeave" }, {
    group = group,
    callback = function() M.refresh(true) end,
  })
  vim.api.nvim_create_autocmd("DiagnosticChanged", {
    group = group,
    callback = function(args)
      if args.buf == vim.api.nvim_get_current_buf() then M.refresh(true) end
    end,
  })
  vim.api.nvim_create_autocmd("InsertEnter", { group = group, callback = clear })
end

return M
