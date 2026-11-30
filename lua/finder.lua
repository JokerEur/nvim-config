-- Telescope pickers in the shared card style (see lua/ui.lua):
--
--   files()  `<leader>ff`  recent files first, git badge, name then dim dir
--   grep()   `<leader>fg`  dim dir/ + name:line, then the matching code
--
-- `layout()` is the card layout strategy registered as "card" in
-- lua/plugins/telescope.lua; every picker uses it.

local ui = require("ui")

local M = {}

-- ── Layout ──────────────────────────────────────────────────────────────
--
-- Docked to the bottom, full width, one box: prompt above results on the left,
-- preview on the right sharing the middle border.
--
--   ╭ title ───────────┬ preview title ──╮
--   │ ❯ prompt          │                 │
--   ├──────────────────┤                 │
--   │ results           │                 │
--   ╰ hints ───────────┴─────────────────╯

local function resolve(value, max, default)
  value = value or default
  if value < 1 then
    value = math.floor(max * value)
  end
  return math.min(value, max)
end

-- The box at screen row `top`, column `left` (1-based, outer edge), `width` x
-- `height` cells including borders.
local function box(picker, top, left, width, height, preview_width)
  local has_preview = preview_width > 0
  local left_width = has_preview and (width - preview_width - 3) or (width - 2)

  local function title(text, pos)
    -- plenary pads titles itself.
    text = type(text) == "string" and vim.trim(text) or ""
    if text == "" then return nil end
    return { { pos = pos, text = text } }
  end

  local layout = {
    prompt = {
      line = top + 1,
      col = left + 1,
      width = left_width,
      height = 1,
      border = { 1, 1, 1, 1 },
      borderchars = { "─", "│", "─", "│", "╭", has_preview and "┬" or "╮", "┤", "├" },
      title = title(picker.prompt_title, "NW"),
      enter = true,
    },
    results = {
      line = top + 3,
      col = left + 1,
      width = left_width,
      height = height - 4,
      border = { 0, 1, 1, 1 },
      borderchars = { "─", "│", "─", "│", "", "", has_preview and "┴" or "╯", "╰" },
      title = title(picker.results_title, "SW"),
      enter = false,
    },
  }
  if has_preview then
    layout.preview = {
      line = top + 1,
      col = left + left_width + 2,
      width = preview_width,
      height = height - 2,
      border = { 1, 1, 1, 0 },
      borderchars = { "─", "│", "─", "│", "", "╮", "╯", "" },
      title = title(picker.preview_title, "NW"),
      enter = false,
      highlight = false,
    }
  end
  return layout
end

-- "card": docked to the bottom, full width, preview on the right.
function M.layout(picker, max_columns, max_lines)
  local cfg = picker.layout_config or {}
  local height = math.max(8, resolve(cfg.height, max_lines, 0.5))
  local top = max_lines - height + 1
  local tabline = vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)
  if tabline and top <= 1 then
    top, height = 2, max_lines - 1
  end

  local preview_width = 0
  if picker.previewer and max_columns >= (cfg.preview_cutoff or 100) then
    preview_width = resolve(cfg.preview_width, max_columns, 0.5)
  end
  return box(picker, top, 1, max_columns, height, preview_width)
end

-- "card_cursor": a small box under the cursor (above it when there is no
-- room), no preview. Used for vim.ui.select (code actions, …).
function M.layout_cursor(picker, max_columns, max_lines)
  local cfg = picker.layout_config or {}
  local width = math.max(30, resolve(cfg.width, max_columns, 60))
  local height = math.max(6, resolve(cfg.height, max_lines, 12))
  -- Shrink to the item count for short static lists (code actions, …).
  local items = picker.finder and type(picker.finder.results) == "table" and #picker.finder.results or 0
  if items > 0 then
    height = math.max(6, math.min(height, items + 4))
  end

  local pos = vim.fn.screenpos(0, vim.fn.line("."), vim.fn.col("."))
  local row = pos.row > 0 and pos.row or math.floor(max_lines / 2)
  local col = pos.col > 0 and pos.col or 1
  local top = row + 1
  if top + height - 1 > max_lines then
    top = math.max(1, row - height)
  end
  local left = math.max(1, math.min(col - 1, max_columns - width + 1))
  return box(picker, top, left, width, height, 0)
end

-- "12/340" on the right of the prompt (plus "+3" for multi-selections).
function M.status_text(picker)
  local total = picker.stats.processed or 0
  if total == 0 then return "" end
  local text = string.format("%d/%d ", total - (picker.stats.filtered or 0), total)
  local selected = #picker:get_multi_selection()
  return selected > 0 and string.format("+%d  %s", selected, text) or text
end

-- ── Entry display ───────────────────────────────────────────────────────

local function file_icon(name)
  local ok, icons = pcall(require, "mini.icons")
  if ok then
    local icon, hl = icons.get("file", name)
    return icon, hl
  end
  return "\u{f0214}", "Normal" -- nf-md-file
end

local function split_path(path)
  local name = vim.fn.fnamemodify(path, ":t")
  local dir = vim.fn.fnamemodify(path, ":h")
  return name, dir ~= "." and dir or ""
end

-- Builds a display string from { text, hl } parts and the highlight ranges
-- telescope expects.
local function render(parts)
  local text, hls = "", {}
  for _, p in ipairs(parts) do
    if p[2] and p[1] ~= "" then
      hls[#hls + 1] = { { #text, #text + #p[1] }, p[2] }
    end
    text = text .. p[1]
  end
  return text, hls
end

-- Git status badges in front of each `files()` entry.
local GIT_BADGES = {
  ["??"] = { "?", "TelescopeGitUntracked" },
  ["A "] = { "A", "TelescopeGitAdd" },
  ["AM"] = { "A", "TelescopeGitAdd" },
  ["M "] = { "M", "TelescopeGitChange" },
  [" M"] = { "M", "TelescopeGitChange" },
  ["MM"] = { "M", "TelescopeGitChange" },
  ["D "] = { "D", "TelescopeGitDelete" },
  [" D"] = { "D", "TelescopeGitDelete" },
  ["R "] = { "R", "TelescopeGitRename" },
  ["RM"] = { "R", "TelescopeGitRename" },
}

-- Absolute path -> porcelain status code for the git repo around `cwd`
-- (empty outside a repo).
local function git_status_map(cwd)
  local root = vim.fn.systemlist({ "git", "-C", cwd, "rev-parse", "--show-toplevel" })[1]
  if vim.v.shell_error ~= 0 or not root then return {} end

  local map = {}
  for _, line in ipairs(vim.fn.systemlist({ "git", "-C", root, "status", "--porcelain=v1", "--untracked-files=all" })) do
    local rest = line:sub(4)
    local arrow = rest:find(" %-> ")
    if arrow then rest = rest:sub(arrow + 4) end
    map[root .. "/" .. rest] = line:sub(1, 2)
  end
  return map
end

-- `M  ui.lua  lua` — badge, icon, file name, then its directory dimmed.
local function file_entry_maker(cwd, git_map)
  local base = require("telescope.make_entry").gen_from_file({ cwd = cwd })
  return function(line)
    local entry = base(line)
    entry.display = function()
      local name, dir = split_path(vim.fn.fnamemodify(line, ":~:."))
      local icon, icon_hl = file_icon(name)
      local badge = GIT_BADGES[git_map[entry.path]]
      return render({
        { badge and badge[1] or " ", badge and badge[2] },
        { " " .. icon .. " ", icon_hl },
        { name },
        { dir ~= "" and ("  " .. dir) or "", "Comment" },
      })
    end
    return entry
  end
end

-- `lua/ ui.lua:42  code` — dim directory, file name, line number, code.
local function grep_entry_maker(opts)
  local base = require("telescope.make_entry").gen_from_vimgrep(opts)
  return function(line)
    local entry = base(line)
    if not entry then return nil end
    entry.display = function(e)
      local name, dir = split_path(e.filename)
      local icon, icon_hl = file_icon(name)
      return render({
        { icon .. " ", icon_hl },
        { dir ~= "" and (dir .. "/") or "", "Comment" },
        { name },
        { ":" .. e.lnum, "LineNr" },
        { "  " .. vim.trim(e.text or "") },
      })
    end
    return entry
  end
end

-- ── Pickers ─────────────────────────────────────────────────────────────

local SELECT_HINTS = { "⏎ open", "^v vsplit", "^x split", "^t trouble" }

local function project_name(cwd)
  return vim.fn.fnamemodify(cwd, ":t")
end

-- Every file under `opts.cwd` (default: cwd); recently opened ones (see
-- lua/mru.lua) first while the prompt is empty.
function M.files(opts)
  opts = opts or {}
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local mru = require("mru")

  local cwd = vim.fs.normalize(opts.cwd or vim.uv.cwd())
  local ok, paths = pcall(vim.fn.systemlist, { "fd", "--type", "f", "--hidden", "--exclude", ".git", "--base-directory", cwd })
  if not ok or vim.v.shell_error ~= 0 then paths = {} end

  local order = {}
  for i, path in ipairs(paths) do
    order[path] = { score = mru.score(cwd .. "/" .. path), idx = i }
  end
  table.sort(paths, function(a, b)
    if order[a].score ~= order[b].score then return order[a].score > order[b].score end
    return order[a].idx < order[b].idx
  end)

  pickers
    .new({ cwd = cwd }, {
      prompt_title = string.format("%s Files · %s", ui.icons.files, project_name(cwd)),
      results_title = ui.hints(SELECT_HINTS),
      finder = finders.new_table({ results = paths, entry_maker = file_entry_maker(cwd, git_status_map(cwd)) }),
      sorter = conf.file_sorter({}),
      previewer = conf.file_previewer({}),
    })
    :find()
end

-- Live ripgrep across the project. `opts.default_text` pre-fills the prompt.
function M.grep(opts)
  opts = opts or {}
  local cwd = opts.cwd or vim.uv.cwd()
  require("telescope.builtin").live_grep(vim.tbl_extend("force", {
    prompt_title = string.format("%s Grep · %s", ui.icons.grep, project_name(cwd)),
    results_title = ui.hints(vim.list_extend({ "^space filter" }, SELECT_HINTS)),
    entry_maker = grep_entry_maker({ cwd = cwd }),
  }, opts))
end

-- Recently opened files anywhere (`:oldfiles`), current project first.
function M.recent()
  local cwd = vim.fs.normalize(vim.uv.cwd())
  local inside, outside = {}, {}
  for _, path in ipairs(vim.v.oldfiles) do
    if vim.uv.fs_stat(path) and not path:find("/%.git/") then
      table.insert(vim.startswith(path, cwd .. "/") and inside or outside, path)
    end
  end
  local conf = require("telescope.config").values
  require("telescope.pickers")
    .new({ cwd = cwd }, {
      prompt_title = ui.icons.files .. " Recent",
      results_title = ui.hints(SELECT_HINTS),
      finder = require("telescope.finders").new_table({
        results = vim.list_extend(inside, outside),
        entry_maker = file_entry_maker(cwd, git_status_map(cwd)),
      }),
      sorter = conf.file_sorter({}),
      previewer = conf.file_previewer({}),
    })
    :find()
end

-- `grep()` seeded with the visual selection (its first line, matched
-- literally rather than as a regex).
function M.grep_selection()
  local saved = vim.fn.getreg('"')
  vim.cmd("noau normal! y")
  local selection = vim.fn.getreg('"')
  vim.fn.setreg('"', saved)
  M.grep({
    default_text = vim.trim(vim.split(selection, "\n", { plain = true })[1] or ""),
    additional_args = { "--fixed-strings" },
    prompt_title = string.format("%s Grep (literal) · %s", ui.icons.grep, project_name(vim.uv.cwd())),
  })
end

-- `● ui.lua  lua` — modified dot, icon, name, dim directory.
local function buffer_entry_maker(opts)
  local base = require("telescope.make_entry").gen_from_buffer(opts)
  return function(item)
    local entry = base(item)
    if not entry then return nil end
    entry.display = function(e)
      local name, dir = split_path(vim.fn.fnamemodify(e.filename, ":~:."))
      local icon, icon_hl = file_icon(name)
      local modified = vim.bo[e.bufnr].modified
      return render({
        { modified and "●" or " ", modified and "DiagnosticWarn" },
        { " " .. icon .. " ", icon_hl },
        { name },
        { dir ~= "" and ("  " .. dir) or "", "Comment" },
      })
    end
    return entry
  end
end

function M.buffers()
  require("telescope.builtin").buffers({
    prompt_title = ui.icons.buffers .. " Buffers",
    sort_mru = true,
    ignore_current_buffer = true,
    entry_maker = buffer_entry_maker({ bufnr_width = 3 }),
    results_title = ui.hints({ "⏎ open", "^d delete", "^v vsplit" }),
    attach_mappings = function(_, map)
      map("i", "<C-d>", require("telescope.actions").delete_buffer)
      return true
    end,
  })
end

function M.commits()
  require("telescope.builtin").git_commits({
    prompt_title = ui.icons.commits .. " Commits",
    results_title = ui.hints({ "⏎ checkout", "^v vsplit diff" }),
  })
end

-- Installed colorschemes, previewed live as the selection moves; esc restores
-- `current` (default: g:colors_name), ⏎ calls `on_pick(name)`.
function M.colorschemes(on_pick, current)
  local actions = require("telescope.actions")
  local action_set = require("telescope.actions.set")
  local action_state = require("telescope.actions.state")
  local before = current or vim.g.colors_name
  local confirmed = false

  -- Plugin schemes only, not the stock ones shipped in $VIMRUNTIME/colors.
  local stock = {}
  for _, file in ipairs(vim.fn.globpath(vim.env.VIMRUNTIME, "colors/*", false, true)) do
    stock[vim.fn.fnamemodify(file, ":t:r")] = true
  end
  local names = vim.tbl_filter(function(name) return not stock[name] end, vim.fn.getcompletion("", "color"))
  table.sort(names, function(a, b)
    if a == before or b == before then return a == before end
    return a < b
  end)

  local function preview()
    local entry = action_state.get_selected_entry()
    if entry then pcall(vim.cmd.colorscheme, entry.value) end
  end

  require("telescope.pickers")
    .new({}, {
      prompt_title = ui.icons.colors .. " Colorscheme",
      results_title = ui.hints({ "⏎ apply", "esc cancel" }),
      layout_config = { height = 15 },
      finder = require("telescope.finders").new_table({ results = names }),
      sorter = require("telescope.config").values.generic_sorter({}),
      attach_mappings = function(prompt_bufnr)
        action_set.shift_selection:enhance({ post = preview })
        actions.select_default:replace(function()
          local entry = action_state.get_selected_entry()
          confirmed = entry ~= nil
          actions.close(prompt_bufnr)
          if entry then on_pick(entry.value) end
        end)
        actions.close:enhance({
          post = function()
            if not confirmed then pcall(vim.cmd.colorscheme, before) end
          end,
        })
        return true
      end,
    })
    :find()
end

function M.buffer_lines()
  require("telescope.builtin").current_buffer_fuzzy_find({
    prompt_title = string.format("%s Search · %s", ui.icons.search, vim.fn.expand("%:t")),
    results_title = ui.hints({ "⏎ jump" }),
    previewer = false,
  })
end

return M
