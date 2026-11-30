-- One look for every floating window: pickers, cards, popups and prompts.
--
--   ╭ 󰈞 Files · nvim ──────────┬ lua/ui.lua ───────────╮
--   │ ❯ query           12/340 │                         │
--   ├──────────────────────────┤  preview                │
--   │▍ ui.lua  lua             │                         │
--   ╰ ⏎ open · ^v vsplit ──────┴─────────────────────────╯
--
-- * rounded border, solid float background (no blend)
-- * title on the left, in `FloatTitle`
-- * key hints in the bottom border, in `FloatFooter`, joined by " · "
--
-- Plugins pick up `M.border` / `M.hints()`; the highlight links below make
-- plugin-specific groups (Telescope, which-key, …) follow the float groups of
-- whatever colorscheme is active.

local M = {}

M.border = "rounded"

M.icons = {
  prompt = "❯ ",
  caret = "▍ ",
  files = "󰈞",
  grep = "󰱼",
  buffers = "󰓩",
  commits = "",
  search = "󰍉",
  colors = "󰏘",
}

-- " ⏎ open · v split · q close " from { "⏎ open", "v split", "q close" }.
function M.hints(list)
  return " " .. table.concat(list, " · ") .. " "
end

-- Telescope options for vim.ui.select (telescope-ui-select and dressing): the
-- card as a small box at the cursor.
function M.telescope_select()
  return {
    layout_strategy = "card_cursor",
    layout_config = { width = 60, height = 14 },
    previewer = false,
    results_title = M.hints({ "⏎ select", "esc cancel" }),
  }
end

-- Diagnostic and git glyphs shared by the cards and the bars.
M.diagnostic_icons = {
  [vim.diagnostic.severity.ERROR] = "\u{f057}", -- nf-fa-times_circle
  [vim.diagnostic.severity.WARN] = "\u{f071}", -- nf-fa-warning
  [vim.diagnostic.severity.INFO] = "\u{f05a}", -- nf-fa-info_circle
  [vim.diagnostic.severity.HINT] = "\u{f0335}", -- nf-md-lightbulb
}
M.git_icons = { added = "+", changed = "~", removed = "−", branch = "\u{e725}" }

local function get_hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

-- "#rrggbb" of a highlight group's `attr` ("fg"/"bg"), or nil.
function M.color(name, attr)
  local v = get_hl(name)[attr]
  return v and string.format("#%06x", v) or nil
end

-- Background of the bars (tabline, statusline): the float surface the tree
-- and the cards sit on, or StatusLine's when the scheme draws floats on the
-- editor background (it would melt into the code).
function M.surface()
  local float, normal = M.color("NormalFloat", "bg"), M.color("Normal", "bg")
  if float and float ~= normal then return float end
  return M.color("StatusLine", "bg") or float or normal
end

-- Background of the cards themselves (the `K` hover, the pickers). The bars
-- sit on it too, drawn as the card's top and bottom border: a `─` rule in
-- `FloatBorder` with the text laid on it, like a card's title and hints.
function M.card_bg()
  return M.color("NormalFloat", "bg") or M.color("Normal", "bg")
end

M.rule = "─"

-- The bars (tabline, statusline, the tree's header) read like the lines of
-- the `K` card: plain text on the surface the tree and the cards sit on,
-- segments parted by a faint " · " as in "Lua · 313 lines · 11.2 KB", no
-- rules, stripes or filled blocks. What is active is marked by color alone:
--
--    NORMAL  ·  󰢱 ui.lua ●  ·   master +4  ·   2
M.divider = "·"

-- Mix `fg` into `bg` ("#rrggbb"): alpha 0 is `bg`, 1 is `fg`. Faded text and
-- the rules are the text color faintly laid over the bar, so they follow any
-- scheme.
function M.blend(fg, bg, alpha)
  local function ch(hex, i) return tonumber(hex:sub(i, i + 1), 16) end
  local out = "#"
  for _, i in ipairs({ 2, 4, 6 }) do
    out = out .. string.format("%02x", math.floor(ch(fg, i) * alpha + ch(bg, i) * (1 - alpha) + 0.5))
  end
  return out
end

local made = {}

-- "%#Group#" drawing `fg` on `bg` ("#rrggbb"), created on first use.
function M.hl(fg, bg, bold)
  local name = ("UiBar%s%s%s"):format(fg:sub(2), bg:sub(2), bold and "B" or "")
  if not made[name] then
    vim.api.nvim_set_hl(0, name, { fg = fg, bg = bg, bold = bold })
    made[name] = true
  end
  return "%#" .. name .. "#"
end

-- Visible width of statusline text without %-items (only "%%" is expected).
local function width(s)
  return vim.api.nvim_strwidth((s:gsub("%%%%", "%%")))
end

-- Render `segments` as one flat line on `base`:
--   { { parts = { { fg, text, bold? }, ... } }, ... }
-- A part's fg is "#hex", a highlight group, or "dim" (the text faded into the
-- bar). Empty segments are skipped. Returns the string and its width.
function M.line(segments, base)
  local text = M.color("Normal", "fg") or "#dcd7ba"
  local dim = M.blend(text, base, 0.5)
  local rule = M.hl(M.blend(text, base, 0.3), base) .. "  " .. M.divider .. "  "
  local s, w = "", 0
  for _, seg in ipairs(segments) do
    if #seg.parts > 0 then
      if w > 0 then
        s, w = s .. rule, w + 5
      end
      for _, p in ipairs(seg.parts) do
        local fg = p[1] == "dim" and dim or p[1]:sub(1, 1) == "#" and p[1] or M.color(p[1], "fg") or text
        s = s .. M.hl(fg, base, p[3]) .. p[2]
        w = w + width(p[2])
      end
    end
  end
  return s, w
end

local LINKS = {
  -- Telescope: prompt, results and preview are one card on the float bg.
  TelescopeNormal = "NormalFloat",
  TelescopePromptNormal = "NormalFloat",
  TelescopeResultsNormal = "NormalFloat",
  TelescopePreviewNormal = "NormalFloat",
  TelescopeBorder = "FloatBorder",
  TelescopePromptBorder = "FloatBorder",
  TelescopeResultsBorder = "FloatBorder",
  TelescopePreviewBorder = "FloatBorder",
  TelescopeTitle = "FloatTitle",
  TelescopePromptTitle = "FloatTitle",
  TelescopePreviewTitle = "FloatTitle",
  -- The results title holds the key hints.
  TelescopeResultsTitle = "FloatFooter",
  TelescopePromptPrefix = "FloatTitle",
  TelescopePromptCounter = "Comment",
  TelescopeSelection = "CursorLine",
  TelescopeSelectionCaret = "FloatTitle",
  TelescopeMultiSelection = "Type",
  TelescopeResultsComment = "Comment",
  TelescopeResultsLineNr = "LineNr",

  WhichKeyNormal = "NormalFloat",
  WhichKeyBorder = "FloatBorder",
  WhichKeyTitle = "FloatTitle",
  -- Same palette as the hover card: accent keys, groups like its
  -- "Defined in …" line, plain text descriptions, dim separators.
  WhichKey = "Special",
  WhichKeyGroup = "Directory",
  WhichKeyDesc = "NormalFloat",
  WhichKeySeparator = "FloatBorder",
  WhichKeyValue = "Comment",

  DressingTitle = "FloatTitle",
  LazyNormal = "NormalFloat",
  MasonNormal = "NormalFloat",
}

local function set_highlights()
  -- Loading a scheme cleared the bar groups; recreate them on next use.
  made = {}
  local float = get_hl("NormalFloat")
  local title = get_hl("FloatTitle")
  -- Titles and hints sit on the border, so give them its background.
  vim.api.nvim_set_hl(0, "FloatTitle", {
    fg = title.fg or get_hl("Title").fg,
    bg = get_hl("FloatBorder").bg or float.bg,
    bold = true,
  })
  vim.api.nvim_set_hl(0, "FloatFooter", {
    fg = get_hl("Comment").fg,
    bg = get_hl("FloatBorder").bg or float.bg,
  })
  for group, target in pairs(LINKS) do
    vim.api.nvim_set_hl(0, group, { link = target })
  end
end

function M.setup()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("UiStyle", { clear = true }),
    callback = set_highlights,
  })
  set_highlights()
end

return M
