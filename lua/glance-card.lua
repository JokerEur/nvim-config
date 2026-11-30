-- Makes the `gr` Glance peek look like the `K` hover card: one rounded box on
-- the float background, the previewed file in the title on the left, the
-- reference list on the right with the method and count in its title and the
-- keys in its footer.
--
-- Glance itself only draws top/bottom lines, so its windows are re-bordered
-- after it lays them out: when it opens and on every resize.

local M = {}

local HINTS = " ⏎ open · v/s split · q close "

local function get_hl(name)
  return vim.api.nvim_get_hl(0, { name = name, link = false })
end

local function set_highlights()
  local function set(group, val) vim.api.nvim_set_hl(0, "Glance" .. group, val) end
  local float_bg = get_hl("NormalFloat").bg
  local line_nr = get_hl("LineNr").fg
  for _, side in ipairs({ "List", "Preview" }) do
    set(side .. "Normal", { link = "NormalFloat" })
    set(side .. "CursorLine", { link = "CursorLine" })
    -- Hide the `~` filler lines.
    set(side .. "EndOfBuffer", { fg = float_bg })
  end
  -- fg only: the background comes from the float.
  set("PreviewLineNr", { fg = line_nr })
  set("PreviewSignColumn", {})
  set("PreviewFoldColumn", {})
  set("Indent", { fg = line_nr })
  set("FoldIcon", { link = "Comment" })
  set("ListFilename", { link = "Directory" })
  set("ListFilepath", { link = "Comment" })
  set("ListCount", { link = "Number" })
  set("ListMatch", { link = "Search" })
  set("TitlePath", { fg = get_hl("Comment").fg, bg = get_hl("FloatTitle").bg or float_bg })
end

-- The two windows share the middle line: ╭─ preview ─┬─ list ─╮
local function borders(list_pos)
  if list_pos == "left" then
    return { "╭", "─", "┬", "│", "┴", "─", "╰", "│" }, { "", "─", "╮", "│", "╯", "─", "", "" }
  end
  return { "┬", "─", "╮", "│", "╯", "─", "┴", "│" }, { "╭", "─", "", "", "", "─", "╰", "│" }
end

local function file_title(filename)
  local path = vim.fn.fnamemodify(filename, ":~:.")
  local dir, name = vim.fn.fnamemodify(path, ":h"), vim.fn.fnamemodify(path, ":t")
  local ok, icon = pcall(function() return (require("mini.icons").get("file", name)) end)
  icon = ok and icon or "\u{f0214}" -- nf-md-file
  local title = { { " " .. icon .. " ", "FloatTitle" } }
  if dir ~= "." then title[#title + 1] = { dir .. "/", "GlanceTitlePath" } end
  title[#title + 1] = { name .. " ", "FloatTitle" }
  return title
end

local function valid(glance)
  return vim.api.nvim_win_is_valid(glance.list.winnr) and vim.api.nvim_win_is_valid(glance.preview.winnr)
end

-- Replace Glance's top/bottom lines with the box. The widths Glance set fill
-- the whole row, so they shrink by the side borders added here.
local function apply(glance)
  if not valid(glance) then return end
  local list_win, preview_win = glance.list.winnr, glance.preview.winnr
  local list_border, preview_border = borders(require("glance.config").options.list.position)
  vim.api.nvim_win_set_config(list_win, {
    border = list_border,
    width = math.max(1, vim.api.nvim_win_get_width(list_win) - 2),
    title = glance.card_list_title,
    title_pos = "left",
    footer = { { HINTS, "FloatFooter" } },
    footer_pos = "right",
  })
  vim.api.nvim_win_set_config(preview_win, {
    border = preview_border,
    width = math.max(1, vim.api.nvim_win_get_width(preview_win) - 1),
    title = glance.card_preview_title,
    title_pos = glance.card_preview_title and "left" or nil,
  })
end

function M.setup()
  local Glance = require("glance")
  local create, on_resize, update_preview = Glance.create, Glance.on_resize, Glance.update_preview

  function Glance:create(opts)
    local glance = create(self, opts)
    local method = require("glance.lsp").methods[opts.method]
    local label = method and method.label or opts.method
    label = label:sub(1, 1):upper() .. label:sub(2)
    glance.card_list_title = { { string.format(" %s · %d ", label, #opts.results), "FloatTitle" } }
    apply(glance)
    return glance
  end

  function Glance:on_resize()
    on_resize(self)
    apply(self)
  end

  function Glance:update_preview(item)
    update_preview(self, item)
    if item and item.filename and not item.is_group and valid(self) then
      self.card_preview_title = file_title(item.filename)
      vim.api.nvim_win_set_config(self.preview.winnr, { title = self.card_preview_title, title_pos = "left" })
    end
  end

  set_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("GlanceCard", { clear = true }),
    callback = set_highlights,
  })
end

return M
