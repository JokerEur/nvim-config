-- neo-tree's own popups in the card style (lua/ui.lua): prompts, confirms,
-- the filter box, the preview and the `?` key list.
--
--   ╭ 󰏫 Enter new name ───────╮      ╭ 󰌌 Neo-tree keys ──────────────╮
--   │ hover-card.lua          │      │ Navigate                      │
--   ╰ ⏎ confirm · esc cancel ─╯      │   l  open                     │
--                                    │   h  close node               │
--   ▍ 󰢱 tree-card.lua                │ …                             │
--     ↑ the cursor line gets the     ╰ press a key to run it · esc ──╯
--       pickers' caret
--
-- * title on the left with an icon, in `FloatTitle`; key hints in the bottom
--   border, in `FloatFooter`
-- * neo-tree's float groups link to the float groups of the colorscheme
-- * the key list runs a command when its key is pressed, like neo-tree's
--
-- Nothing here changes a mapping; it only changes how things look.

local M = {}

local ui = require("ui")

local ICONS = {
  input = "\u{f03eb}", -- nf-md-pencil
  confirm = "\u{f071}", -- nf-fa-warning
  filter = ui.icons.search,
  preview = "\u{f0208}", -- nf-md-eye
  help = "\u{f030c}", -- nf-md-keyboard
  git = "\u{f02a2}", -- nf-md-git
  folder = "\u{f0253}", -- nf-md-folder_open
}

local HINTS = {
  input = { "⏎ confirm", "esc cancel" },
  confirm = { "y/n ⏎", "esc cancel" },
  fuzzy = { "⏎ open", "^n/^p move", "esc cancel" },
  search = { "⏎ filter", "esc cancel" },
  preview = { "P close" },
  git = { "ga add", "gu unstage", "gc commit", "q close" },
  window = { "q close", "? keys" },
}

-- Set by the wrapped inputs.input / inputs.confirm for the popup_options call
-- they make, so the popup knows what it is for.
local next_kind

local function kind_of(title, opts)
  if next_kind then return next_kind end
  if title:find("Preview") then return "preview" end
  -- A source opened as a float ("Neo-tree Git_status").
  if title:find("^Neo%-tree Git") then return "git" end
  if title:find("^Neo%-tree ") then return "window" end
  if title:find("^git commit") then return "input" end
  if opts and opts.relative == "win" then
    return title:find("^Search") and "search" or "fuzzy"
  end
  return "input"
end

-- "Enter new name:" -> "Enter new name"; "Neo-tree Git_status" -> "Git status".
local function clean(title)
  title = vim.trim(title):gsub(":$", ""):gsub("^Neo%-tree ", ""):gsub("_", " ")
  return title
end

local function patch_popups()
  local popups = require("neo-tree.ui.popups")
  local NuiText = require("nui.text")
  local original = popups.popup_options

  popups.popup_options = function(title, min_width, override)
    local kind = kind_of(title or "", override)
    local opts = original(title, min_width, override)
    local icon = (kind == "fuzzy" or kind == "search") and ICONS.filter or ICONS[kind] or ICONS.folder
    if title and title:find("^git commit") then icon = ICONS.git end
    local text = " " .. icon .. " " .. clean(title or "") .. " "
    local hints = HINTS[kind] and ui.hints(HINTS[kind])

    opts.border = {
      style = ui.border,
      highlight = "FloatBorder",
      text = {
        top = NuiText(text, "FloatTitle"),
        top_align = "left",
        bottom = hints and NuiText(hints, "FloatFooter") or nil,
        bottom_align = "left",
      },
    }
    opts.win_options = vim.tbl_extend("force", opts.win_options or {}, {
      winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder",
    })

    -- Prompts are sized to their title; make room for the hints too, and keep
    -- the popup on screen (the tree is docked on the right edge).
    if type(opts.size) == "number" then
      local need = math.max(vim.fn.strdisplaywidth(text), hints and vim.fn.strdisplaywidth(hints) or 0)
      if opts.size < need + 2 then opts.size = need + 2 end
      if opts.relative == "cursor" then
        local last = vim.fn.screencol() + opts.size + 2
        opts.position = { row = 1, col = last > vim.o.columns and vim.o.columns - last or 0 }
      end
    end
    return opts
  end

  local inputs = require("neo-tree.ui.inputs")
  for name, kind in pairs({ input = "input", confirm = "confirm" }) do
    local fn = inputs[name]
    inputs[name] = function(...)
      next_kind = kind
      local ok, res = pcall(fn, ...)
      next_kind = nil
      if not ok then error(res, 0) end
      return res
    end
  end
end

---------------------------------------------------------------------------
-- `?`: the key list as a card, grouped like the mappings in neo-tree.lua
---------------------------------------------------------------------------

local GROUPS = {
  { "Navigate", { "toggle_node", "open", "close_node", "close_all_nodes", "expand_all_nodes", "navigate_up", "set_root", "prev_source", "next_source" } },
  { "Open", { "open_split", "open_vsplit", "open_tabnew", "toggle_preview", "open_drop", "open_with_window_picker" } },
  { "Files", { "add", "add_directory", "delete", "rename", "copy_to_clipboard", "cut_to_clipboard", "paste_from_clipboard", "copy", "move", "buffer_delete" } },
  { "Search", { "fuzzy_finder", "fuzzy_finder_directory", "fuzzy_sorter", "filter_on_submit", "clear_filter" } },
  { "Git", { "git_add_all", "git_unstage_file", "git_add_file", "git_revert_file", "git_commit", "git_push", "git_commit_and_push" } },
  { "View", { "info card", "toggle_hidden", "refresh", "close_window", "show_help" } },
  { "Sort", { "order_by_created", "order_by_diagnostics", "order_by_modified", "order_by_name", "order_by_size", "order_by_type", "order_by_git_status" } },
}

-- command -> { group index, position in the group }
local group_of = {}
for i, g in ipairs(GROUPS) do
  for j, cmd in ipairs(g[2]) do group_of[cmd] = { i, j } end
end

local KEY_NAMES = {
  ["<cr>"] = "⏎", ["<space>"] = "space", ["<bs>"] = "⌫", ["<esc>"] = "esc", ["<tab>"] = "⇥",
}

local function key_label(key)
  local name = KEY_NAMES[key:lower()]
  if name then return name end
  return (key:gsub("^<[cC]%-(.)>$", "^%1"))
end

local ns = vim.api.nvim_create_namespace("tree_popups_help")

local function show_help(state, title, prefix)
  local tree_win = state.winid
  local entries, key_width = {}, 0
  for key, mapping in pairs(state.resolved_mappings or {}) do
    local show = not prefix or (#key > #prefix and key:sub(1, #prefix) == prefix)
    if show then
      local rest = prefix and key:sub(#prefix + 1) or key
      local place = group_of[mapping.text] or { #GROUPS + 1, 0 }
      local e = {
        key = rest,
        label = key_label(rest),
        text = (mapping.text or "?"):gsub("_", " "),
        group = place[1],
        order = place[2],
        hidden = rest:find("Mouse") ~= nil,
        handler = mapping.handler,
      }
      entries[#entries + 1] = e
      if not e.hidden then key_width = math.max(key_width, vim.fn.strdisplaywidth(e.label)) end
    end
  end
  table.sort(entries, function(a, b)
    if a.group ~= b.group then return a.group < b.group end
    if a.order ~= b.order then return a.order < b.order end
    if a.key:lower() ~= b.key:lower() then return a.key:lower() < b.key:lower() end
    return a.key > b.key -- lowercase first
  end)

  local lines, marks, group = {}, {}, nil
  for _, e in ipairs(entries) do
    if not e.hidden then
      if e.group ~= group and not prefix then
        group = e.group
        lines[#lines + 1] = " " .. (GROUPS[group] and GROUPS[group][1] or "Other")
        marks[#marks + 1] = { #lines - 1, 0, #lines[#lines], "Directory" }
      end
      local pad = string.rep(" ", key_width - vim.fn.strdisplaywidth(e.label))
      local line = "   " .. pad .. e.label .. "  " .. e.text
      lines[#lines + 1] = line
      marks[#marks + 1] = { #lines - 1, 3, 3 + #pad + #e.label, "Special" }
    end
  end

  local width = 30
  for _, l in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(l) + 1) end
  local footer = ui.hints({ "press a key to run it", "esc close" })
  width = math.min(math.max(width, vim.fn.strdisplaywidth(footer)), 60)
  local height = math.min(#lines, vim.o.lines - vim.o.cmdheight - 4)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  for _, m in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4] })
  end

  -- Beside the tree, like the info card.
  local pos = vim.api.nvim_win_get_position(tree_win)
  local col = pos[2] > 0 and math.max(0, pos[2] - width - 3) or pos[2] + vim.api.nvim_win_get_width(tree_win) + 1
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", row = pos[1], col = col, width = width, height = height,
    border = ui.border, style = "minimal", zindex = 50,
    title = { { " " .. ICONS.help .. " " .. (title and clean(title) or "Neo-tree keys") .. " ", "FloatTitle" } },
    title_pos = "left",
    footer = { { footer, "FloatFooter" } },
    footer_pos = "left",
  })
  vim.wo[win].winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder"
  vim.wo[win].cursorline = false

  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  vim.keymap.set("n", "<esc>", close, { buffer = buf, nowait = true })
  for _, e in ipairs(entries) do
    if not e.key:lower():find("^<esc") then
      vim.keymap.set("n", e.key, function()
        close()
        if vim.api.nvim_win_is_valid(tree_win) then vim.api.nvim_set_current_win(tree_win) end
        e.handler()
      end, { buffer = buf, nowait = true })
    end
  end
  vim.api.nvim_create_autocmd("BufLeave", { buffer = buf, once = true, callback = vim.schedule_wrap(close) })
end

local function patch_help()
  local help = require("neo-tree.sources.common.help")
  local original = help.show
  help.show = function(state, title, prefix, sorter)
    if sorter then return original(state, title, prefix, sorter) end
    show_help(state, title, prefix)
  end
end

---------------------------------------------------------------------------
-- The pickers' `▍` caret on the tree's cursor line
---------------------------------------------------------------------------

local caret_ns = vim.api.nvim_create_namespace("tree_popups_caret")

local function set_caret()
  local cursor
  vim.api.nvim_set_decoration_provider(caret_ns, {
    on_win = function(_, win, buf)
      if vim.bo[buf].filetype ~= "neo-tree" or win ~= vim.api.nvim_get_current_win() then
        return false
      end
      cursor = vim.api.nvim_win_get_cursor(win)[1] - 1
    end,
    on_line = function(_, _, buf, row)
      if row ~= cursor then return end
      vim.api.nvim_buf_set_extmark(buf, caret_ns, row, 0, {
        virt_text = { { "▍", "NeoTreeCaret" } },
        virt_text_pos = "overlay",
        virt_text_win_col = 0,
        ephemeral = true,
      })
    end,
  })
end

---------------------------------------------------------------------------

local LINKS = {
  NeoTreeFloatNormal = "NormalFloat",
  NeoTreeFloatBorder = "FloatBorder",
  NeoTreeFloatTitle = "FloatTitle",
  NeoTreeTitleBar = "FloatTitle",
  NeoTreeMessage = "Comment",
  NeoTreeDimText = "Comment",
  NeoTreeDotfile = "Comment",
  NeoTreeHiddenByName = "Comment",
  NeoTreeFilterTerm = "Special",
  NeoTreePreview = "Visual",
}

local function set_highlights()
  for group, target in pairs(LINKS) do
    vim.api.nvim_set_hl(0, group, { link = target })
  end
  local cursorline = vim.api.nvim_get_hl(0, { name = "CursorLine", link = false })
  local title = vim.api.nvim_get_hl(0, { name = "FloatTitle", link = false })
  vim.api.nvim_set_hl(0, "NeoTreeCaret", { fg = title.fg, bg = cursorline.bg })
end

function M.setup()
  patch_popups()
  patch_help()
  set_caret()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("TreePopups", { clear = true }),
    -- After ui.lua's FloatTitle and neo-tree's own defaults.
    callback = function() vim.schedule(set_highlights) end,
  })
  set_highlights()
end

return M
