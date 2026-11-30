-- The completion menu and its documentation card.
--
-- Menu rows:
--
--   ╭───────────────────────────────────────────────────────╮
--   │󰊕 useState(initial)~  Function  react          ts_ls   │
--   │󰆧 useRef              Function  react          ts_ls   │
--   │  username            Variable  string         ts_ls   │
--   ╰──────────────────────────────────────────────── 1/14 ─╯
--
--   * the kind icon first, so the label lines up with the typed text
--   * the label with its signature (labelDetails), `~` = expands a snippet
--   * the kind name in the kind's color
--   * where it comes from (the module an auto-import pulls it from) or its
--     type, then which server / source offered it
--   * the selected position and the match count in the bottom border
--
-- Docs, drawn like the `K` hover card (lua/hover-card.lua):
--
--   * the same markdown rendering: treesitter highlighting, concealed code
--     fences, `---` expanded to a full-width rule, plaintext docs kept verbatim
--   * kind and answering server (or source) in the title on the left
--   * a deprecation warning, what an LSP snippet expands to, and the imports
--     accepting the item adds elsewhere in the file
--   * a scroll hint in the bottom border when the docs don't fit
--   * the same size limits, border and highlights
--
-- nvim-cmp has no hook for its docs window, so its `open` is replaced. The
-- window itself, <C-f>/<C-b> scrolling and the placement next to the menu stay
-- cmp's.

local M = {}

local hover = require("hover-card")
local ui = require("ui")

local SOURCE_NAMES = {
  luasnip = "snippet",
  buffer = "buffer",
  path = "path",
}

local ABBR_MAX = 40
local DETAIL_MAX = 80
local DEPRECATED_ICON = "\u{f0026}" -- nf-md-alert
local IMPORT_ICON = "\u{f02fa}" -- nf-md-import

local function kind_name(e)
  return require("cmp.types").lsp.CompletionItemKind[e:get_kind()] or "Text"
end

-- "lua_ls" for LSP items, "snippet" / "buffer" / "path" for the others.
local function source_name(e)
  local name = e.source.name
  if name == "nvim_lsp" then
    local client = e.source.source and e.source.source.client
    return client and client.name or name
  end
  return SOURCE_NAMES[name] or name
end

local function title(e)
  local kind = kind_name(e)
  local icon = require("lspkind").symbolic(kind)
  return hover.title({ (icon ~= "" and icon .. " " or "") .. kind, source_name(e) })
end

local function truncate(s, max)
  if vim.fn.strchars(s) <= max then return s end
  return vim.fn.strcharpart(s, 0, max - 1) .. "…"
end

-- The module it comes from (labelDetails.description) or the first line of
-- its detail; nil when that only repeats the kind (lua_ls: "function").
local function short_detail(item, kind)
  local ld = item.labelDetails
  local text = ld and ld.description or ""
  if text == "" and type(item.detail) == "string" then
    text = item.detail:match("^[^\n]*")
  end
  text = vim.trim(text)
  if text == "" or text:lower() == kind:lower() then return nil end
  return text
end

-- `formatting.format` for cmp; fields { "icon", "abbr", "kind", "menu" }.
function M.format(e, item)
  local ci = e.completion_item
  local kind = kind_name(e)

  item.icon = require("lspkind").symbolic(kind)
  item.icon_hl_group = "CmpItemKind" .. kind

  -- Signature after the label, before cmp's snippet `~`.
  local sig = ci.labelDetails and ci.labelDetails.detail
  if type(sig) == "string" and sig ~= "" then
    local label, tilde = item.abbr:match("^(.-)(~?)$")
    if not label:find(sig, 1, true) then item.abbr = label .. sig .. tilde end
  end
  item.abbr = truncate(item.abbr, ABBR_MAX)
  item.kind = kind

  local detail = short_detail(ci, kind)
  local src = source_name(e)
  item.menu = detail and (truncate(detail, DETAIL_MAX) .. "  " .. src) or src
  return item
end

-- Snippet body with placeholders resolved to their default text.
local function expand_snippet(text)
  local prev
  repeat
    prev = text
    text = text:gsub("%${%d+:([^{}]*)}", "%1"):gsub("%${%d+|([^,|}]*)[^}]*|}", "%1")
  until text == prev
  return (text:gsub("%${?%d+}?", ""))
end

-- Multi-line body an LSP snippet inserts (`if`, `for`, …), else nil.
local function snippet_body(item)
  if item.insertTextFormat ~= 2 then return nil end
  local text = item.textEdit and item.textEdit.newText or item.insertText
  if type(text) ~= "string" or not text:find("\n") then return nil end
  return vim.split(expand_snippet(text), "\n")
end

-- Text that `additionalTextEdits` (auto-imports) add elsewhere in the file.
local function extra_edits(item)
  local lines = {}
  for _, edit in ipairs(item.additionalTextEdits or {}) do
    for _, l in ipairs(vim.split(edit.newText or "", "\n", { trimempty = true })) do
      if l:match("%S") and #lines < 4 then lines[#lines + 1] = l end
    end
  end
  return #lines > 0 and lines or nil
end

-- Signature (`detail`) as code in the buffer's language, then the docs. The
-- detail is dropped when the docs already show it (lua_ls: "function" above
-- the full signature) or it only names the kind.
local function doc_lines(e)
  local item = e.completion_item
  local doc = item.documentation
  if type(doc) == "string" then doc = { kind = "plaintext", value = doc } end
  local body = type(doc) == "table" and hover.markdown_lines(doc)
  local ft = e.context.filetype:match("^[^.]*")

  local lines = {}
  local function section(header, code)
    if #lines > 0 then lines[#lines + 1] = "---" end
    lines[#lines + 1] = header
    lines[#lines + 1] = "```" .. ft
    vim.list_extend(lines, code)
    lines[#lines + 1] = "```"
  end

  if e:is_deprecated() then
    lines = { DEPRECATED_ICON .. " **Deprecated**" }
  end
  local detail = type(item.detail) == "string" and vim.trim(item.detail) or ""
  if detail:lower() == kind_name(e):lower() then detail = "" end
  if detail ~= "" and not (body and table.concat(body, "\n"):find(detail, 1, true)) then
    lines[#lines + 1] = "```" .. ft
    vim.list_extend(lines, vim.split(detail, "\n"))
    lines[#lines + 1] = "```"
  end

  if body then
    if #lines > 0 then lines[#lines + 1] = "---" end
    vim.list_extend(lines, body)
  end

  local snippet = e.source.name == "nvim_lsp" and snippet_body(item)
  if snippet then section("*Expands to*", snippet) end

  local imports = extra_edits(item)
  if imports then section(IMPORT_ICON .. " *Also adds*", imports) end
  return lines
end

-- Mirrors cmp's docs_view.open, with the content and title of the hover card.
local function open(self, e, view, bottom_up)
  local window = require("cmp.utils.window")
  local documentation = require("cmp.config").get().window.documentation
  if not documentation then return end
  if not e or not view then return self:close() end

  local border_info = window.get_border_info({ style = documentation })
  local right_space = vim.o.columns - (view.col + view.width) - 1
  local left_space = view.col - 1
  local max_width = math.max(left_space, right_space)
  if documentation.max_width > 0 then
    max_width = math.min(documentation.max_width, max_width)
  end
  max_width = max_width - border_info.horiz

  local buf = self.window:get_buffer()
  if not self.entry or e.id ~= self.entry.id then
    local lines = doc_lines(e)
    if #lines == 0 then return self:close() end
    self.entry = e

    local width = vim.lsp.util._make_floating_popup_size(lines, { max_width = max_width })
    lines = vim.lsp.util._normalize_markdown(lines, { width = width })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    if vim.bo[buf].filetype ~= "markdown" then
      vim.bo[buf].filetype = "markdown"
      pcall(vim.treesitter.start, buf)
    end
  end
  vim.bo[buf].modified = false

  local width, height = vim.lsp.util._make_floating_popup_size(vim.api.nvim_buf_get_lines(buf, 0, -1, false), {
    max_width = max_width,
    max_height = documentation.max_height - border_info.vert,
  })
  if width <= 0 or height <= 0 then return self:close() end

  local right_col = view.col + view.width
  local left_col = view.col - width - border_info.horiz
  local col, left
  if right_space >= width and left_space >= width then
    if right_space < left_space then
      col, left = left_col, true
    else
      col = right_col
    end
  elseif right_space >= width then
    col = right_col
  elseif left_space >= width then
    col, left = left_col, true
  else
    return self:close()
  end

  local row = bottom_up and math.max(view.row - (height + border_info.vert - view.height), 1) or view.row

  self.window:option("winblend", documentation.winblend)
  self.window:option("winhighlight", documentation.winhighlight)
  local style = {
    relative = "editor",
    style = "minimal",
    width = width,
    height = height,
    row = row,
    col = col + documentation.col_offset,
    border = documentation.border,
    title = title(e),
    title_pos = "left",
    zindex = documentation.zindex or 50,
  }
  self.window:open(style)
  if not self.window.win then return end

  -- The concealed ``` lines take no room, like in the hover card.
  local text_height = vim.api.nvim_win_text_height(self.window.win, {}).all
  if text_height < height then
    style.height = text_height
    self.window:open(style)
  end

  -- Docs taller than the card: say how to scroll them.
  if text_height > style.height then
    style.footer = { { ui.hints({ "^f/^b scroll" }), "FloatFooter" } }
    style.footer_pos = "right"
    self.window:open(style)
  end

  -- Correct left-col for scrollbar existence.
  if left then
    style.col = col - self.window:info().scrollbar_offset - documentation.col_offset
    self.window:open(style)
  end
end

-- " 3/14 " (selected / matches) or " 14 " in the menu's bottom border. The
-- position counts from the cursor side, also when the menu opens above it.
local function show_position(view)
  local win = view.entries_win.win
  if not win or not vim.api.nvim_win_is_valid(win) then return end
  local n = #view.entries
  local text = (" %d "):format(n)
  if vim.wo[win].cursorline then
    local row = vim.api.nvim_win_get_cursor(win)[1]
    text = (" %d/%d "):format(view:is_direction_top_down() and row or n - row + 1, n)
  end
  local footer = { { text, "FloatFooter" } }
  view.entries_win.style.footer = footer
  view.entries_win.style.footer_pos = "right"
  vim.api.nvim_win_set_config(win, { footer = footer, footer_pos = "right" })
end

-- Fallback kind colors for colorschemes that don't color each kind (cmp's own
-- fallback paints them all `Special`), and matched characters in bold.
local KIND_COLORS = {
  Text = "Comment", Method = "Function", Function = "Function", Constructor = "Type",
  Field = "@variable.member", Variable = "Identifier", Class = "Type", Interface = "Type",
  Module = "@module", Property = "@property", Unit = "Number", Value = "Number",
  Enum = "Type", Keyword = "Keyword", Snippet = "Special", Color = "Special",
  File = "Directory", Reference = "Special", Folder = "Directory", EnumMember = "Constant",
  Constant = "Constant", Struct = "Type", Event = "Special", Operator = "Operator",
  TypeParameter = "Type",
}

function M.highlights()
  for kind, target in pairs(KIND_COLORS) do
    vim.api.nvim_set_hl(0, "CmpItemKind" .. kind .. "Default", { link = target })
  end
  for _, group in ipairs({ "CmpItemAbbrMatch", "CmpItemAbbrMatchFuzzy" }) do
    local hl = vim.api.nvim_get_hl(0, { name = group, link = false })
    hl.bold = true
    vim.api.nvim_set_hl(0, group, hl)
  end
  -- The detail / source column stays quieter than the label.
  vim.api.nvim_set_hl(0, "CmpItemMenu", { link = "Comment" })
end

function M.setup()
  require("cmp.view.docs_view").open = open

  local entries_view = require("cmp.view.custom_entries_view")
  for _, name in ipairs({ "open", "_select" }) do
    local orig = entries_view[name]
    entries_view[name] = function(self, ...)
      orig(self, ...)
      show_position(self)
    end
  end

  -- After cmp's own ColorScheme autocmd, which resets the kind fallbacks.
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("CompletionCard", { clear = true }),
    callback = M.highlights,
  })
  M.highlights()
end

-- Options for cmp's `window.documentation`.
function M.window()
  return {
    border = require("ui").border,
    winhighlight = hover.WINHIGHLIGHT,
    max_width = hover.MAX_WIDTH,
    max_height = hover.MAX_HEIGHT,
  }
end

return M
