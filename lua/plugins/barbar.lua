return {
  'romgrk/barbar.nvim',
  dependencies = {
    'nvim-tree/nvim-web-devicons',
    'lewis6991/gitsigns.nvim',
  },
  init = function()
    -- Prevent barbar from doing its own auto-setup (we configure it manually)
    vim.g.barbar_auto_setup = false
    -- Set background early to prevent flash
    vim.opt.background = "dark"
  end,
  config = function()
    -- Enable tabline
    vim.opt.showtabline = 2

    -- The tabline as flat tabs on the panels' surface (lua/ui.lua `line`),
    -- in the colors of the active scheme:
    --
    --   1 󰢱 init.lua  2 +3    2 󰢱 ui.lua ●          4  ·   12  ·  ↑2  ·  󰉋 nvim
    --
    -- * like the lines of the `K` card: no pills, stripes or filled blocks,
    --   every tab sits on the same surface and is told apart by color only —
    --   the current one bright and bold with its number in the accent, the
    --   rest faded; the alternate (<C-^>) one is italic
    -- * the number is the buffer's <A-n> slot
    -- * per buffer: every diagnostic severity and its git hunks (+ ~ −), so
    --   the buffers that need attention stand out without opening them
    -- * on the right, the workspace: errors and warnings across all files,
    --   commits to push/pull, and the project
    -- * above the tree, the tree's header: its root folder and branch
    --
    --    󰙅 nvim  ·   master
    local ui = require("ui")
    local S = vim.diagnostic.severity

    local function diag(sev)
      return { enabled = true, icon = ui.diagnostic_icons[sev] .. ' ' }
    end

    require('barbar').setup({
      animation = false,
      auto_hide = false,
      -- The current/total tabpage counter on the right, only once there are
      -- several tabpages.
      tabpages = true,
      clickable = true,
      focus_on_close = 'previous',
      insert_at_end = true,
      highlight_alternate = true,
      highlight_visible = true,
      highlight_inactive_file_icons = true,

      icons = {
        buffer_index = true,
        buffer_number = false,
        button = false,
        -- No marks between the tabs: just room, like words in a card.
        separator = { left = '', right = '' },
        inactive = { separator = { left = '', right = '' } },
        separator_at_end = false,
        modified = { button = '●' },
        pinned = { button = '\u{f0403}', filename = true }, -- nf-md-pin
        diagnostics = {
          [S.ERROR] = diag(S.ERROR),
          [S.WARN] = diag(S.WARN),
          [S.INFO] = diag(S.INFO),
          [S.HINT] = diag(S.HINT),
        },
        gitsigns = {
          added = { enabled = true, icon = ui.git_icons.added },
          changed = { enabled = true, icon = ui.git_icons.changed },
          deleted = { enabled = true, icon = ui.git_icons.removed },
        },
        filetype = { enabled = true, custom_colors = false },
      },

      -- Above the tree: the name of the panel (replaced by its header below).
      sidebar_filetypes = {
        ["neo-tree"] = { event = "BufWipeout", text = " \u{f0645} Explorer", align = "left" },
        outline = true,
      },

      maximum_length = 30,
      minimum_padding = 2,
      maximum_padding = 2,
      no_name_title = "[Scratch]",
    })

    -- =====================================================================
    -- Follow the active colorscheme.
    --
    -- Schemes like moonfly ship no barbar groups, so derive them from the
    -- standard ones and re-apply on every ColorScheme (loading a scheme wipes
    -- custom highlights first).
    -- =====================================================================
    local function pick(attr, groups, fallback)
      for _, g in ipairs(groups) do
        local c = ui.color(g, attr)
        if c then return c end
      end
      return fallback
    end

    local function apply_barbar_highlights()
      local fg      = pick("fg", { "Normal" }, "#DCD7BA")
      local bar     = ui.card_bg() or "#1F1F28"
      local dim     = pick("fg", { "Comment", "NonText" }, "#727169")
      local accent  = pick("fg", { "FloatTitle", "Function" }, "#7E9CD8")
      local mod     = pick("fg", { "DiagnosticWarn", "WarningMsg" }, "#E6C384")
      local err     = pick("fg", { "DiagnosticError", "ErrorMsg" }, "#E46876")
      local info    = pick("fg", { "DiagnosticInfo" }, "#658594")
      local hint    = pick("fg", { "DiagnosticHint" }, "#6A9589")
      local git_add = pick("fg", { "GitSignsAdd", "diffAdded", "Added" }, "#76946A")
      local git_chg = pick("fg", { "GitSignsChange", "diffChanged", "Changed" }, "#DCA561")
      local git_del = pick("fg", { "GitSignsDelete", "diffRemoved", "Removed" }, "#C34043")

      local function set(group, spec)
        vim.api.nvim_set_hl(0, group, spec)
      end

      -- One state: Current (focused), Visible (in another window), Alternate
      -- (<C-^>), Inactive. `bg` is its background, `name` the file name's
      -- color, `sign` the (empty) separator's.
      local function state(prefix, bg, name, sign, extra)
        local current = prefix == "Current"
        set("Buffer" .. prefix, vim.tbl_extend("force", { fg = name, bg = bg }, extra or {}))
        set("Buffer" .. prefix .. "Index", { fg = current and accent or dim, bg = bg, bold = current })
        set("Buffer" .. prefix .. "Number", { fg = dim, bg = bg })
        set("Buffer" .. prefix .. "Mod", vim.tbl_extend("force", { fg = mod, bg = bg }, extra or {}))
        set("Buffer" .. prefix .. "ModBtn", { fg = mod, bg = bg })
        set("Buffer" .. prefix .. "Btn", { fg = dim, bg = bg })
        set("Buffer" .. prefix .. "Sign", { fg = sign, bg = bg })
        set("Buffer" .. prefix .. "SignRight", { fg = sign, bg = bg })
        set("Buffer" .. prefix .. "Target", { fg = err, bg = bg, bold = true })
        set("Buffer" .. prefix .. "Pin", { fg = name, bg = bg })
        set("Buffer" .. prefix .. "PinBtn", { fg = accent, bg = bg })
        set("Buffer" .. prefix .. "ERROR", { fg = err, bg = bg })
        set("Buffer" .. prefix .. "WARN", { fg = mod, bg = bg })
        set("Buffer" .. prefix .. "INFO", { fg = info, bg = bg })
        set("Buffer" .. prefix .. "HINT", { fg = hint, bg = bg })
        set("Buffer" .. prefix .. "ADDED", { fg = git_add, bg = bg })
        set("Buffer" .. prefix .. "CHANGED", { fg = git_chg, bg = bg })
        set("Buffer" .. prefix .. "DELETED", { fg = git_del, bg = bg })
      end

      -- All on the bar's surface, so the tabs flow into each other and into
      -- the tree's header; only the text says which one is current.
      local faded = ui.blend(fg, bar, 0.55)
      state("Current", bar, fg, bar, { bold = true })
      state("Visible", bar, ui.blend(fg, bar, 0.8), bar)
      state("Alternate", bar, faded, bar, { italic = true })
      state("Inactive", bar, faded, bar)

      set("BufferTabpageFill", { fg = dim, bg = bar })
      set("BufferOffset", { fg = accent, bg = bar, bold = true })
      set("BufferTabpages", { fg = accent, bg = bar, bold = true })
      set("BufferTabpagesSep", { fg = dim, bg = bar })
      set("BufferScrollArrow", { fg = accent, bg = bar })

      -- barbar caches each filetype icon's group with the old backgrounds
      -- (guarded by hlexists); rebuild them against the ones set above.
      local ok_icons, barbar_icons = pcall(require, "barbar.icons")
      if ok_icons then
        barbar_icons.set_highlights()
      end
    end

    -- Schedule so our groups land AFTER the scheme's own barbar highlights and
    -- barbar's internal per-render setup (both run synchronously during the
    -- ColorScheme event); otherwise the active-buffer groups get reverted.
    local function schedule_barbar_highlights()
      vim.schedule(function()
        apply_barbar_highlights()
        -- The workspace summary and the header use the scheme's colors too.
        if package.loaded["barbar.ui.render"] then require("barbar.ui.render").update() end
      end)
    end

    -- =====================================================================
    -- The workspace summary and the tree's header (see the top).
    -- =====================================================================
    local git_info = require("git-info")
    local strwidth = vim.api.nvim_strwidth
    local ICONS = {
      project = "\u{f024b}", -- nf-md-folder
      tree = "\u{f0645}", -- nf-md-file_tree
      ahead = "↑",
      behind = "↓",
      clean = "\u{f00c}", -- nf-fa-check
    }

    local function esc(s) return (s:gsub("%%", "%%%%")) end

    local function tree_open()
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "neo-tree" then return true end
      end
      return false
    end

    local function tree_root()
      local ok, manager = pcall(require, "neo-tree.sources.manager")
      local state = ok and manager.get_state("filesystem")
      return state and state.path or vim.uv.cwd()
    end

    local function project_name(root)
      local name = vim.fn.fnamemodify(root, ":t")
      return esc(name ~= "" and name or root)
    end

    -- The workspace summary:   4  ·   12  ·  ↑2 ↓1  ·  󰉋 nvim
    -- (the project only while the tree, whose header names it, is closed)
    local function summary()
      local bar = ui.card_bg() or "#1f1f28"
      local segments = {}

      local counts = vim.diagnostic.count(nil)
      local problems = {}
      for _, sev in ipairs({ S.ERROR, S.WARN }) do
        if (counts[sev] or 0) > 0 then
          if #problems > 0 then problems[#problems + 1] = { "Normal", " " } end
          problems[#problems + 1] = { sev == S.ERROR and "DiagnosticError" or "DiagnosticWarn",
            ui.diagnostic_icons[sev] .. " " .. counts[sev] }
        end
      end
      if #problems == 0 and #vim.lsp.get_clients() > 0 then problems = { { "DiagnosticOk", ICONS.clean } } end
      segments[#segments + 1] = { parts = problems }

      local r = git_info.get()
      local sync = {}
      if r.repo and r.upstream then
        if r.ahead > 0 then sync[#sync + 1] = { "GitSignsAdd", ICONS.ahead .. r.ahead } end
        if r.behind > 0 then
          if #sync > 0 then sync[#sync + 1] = { "Normal", " " } end
          sync[#sync + 1] = { "GitSignsChange", ICONS.behind .. r.behind }
        end
      end
      segments[#segments + 1] = { parts = sync }

      if not tree_open() then
        segments[#segments + 1] = { parts = { { "FloatTitle", ICONS.project .. " " .. project_name(vim.uv.cwd()), true } } }
      end

      local str, width = ui.line(segments, bar)
      if width == 0 then return "", 0 end
      return "%#BufferTabpageFill# " .. str .. "%#BufferTabpageFill# ", width + 2
    end

    -- Make room for the summary: take its width off the buffers' area, so
    -- barbar fills (and scrolls) the buffers in what is left.
    local layout = require("barbar.ui.layout")
    local calculate = layout.calculate
    local pending = ""
    layout.calculate = function(...)
      local data = calculate(...)
      local str, width = summary()
      if width > data.buffers.width / 2 then str, width = "", 0 end
      pending = str
      local b = data.buffers
      b.width = b.width - width
      b.unpinned_allocated_width = b.unpinned_allocated_width - width
      b.scroll_max = math.max(0, b.unpinned_width - b.unpinned_allocated_width)
      return data
    end

    -- The tree's header, in `width` cells:   󰙅 nvim  ·   master
    local function header(width)
      local bar = ui.card_bg() or "#1f1f28"
      local root = tree_root()
      local r = git_info.get(root)
      local segments = { { parts = { { "FloatTitle", ICONS.tree .. " " .. project_name(root), true } } } }
      if r.repo and r.branch then
        segments[2] = { parts = { { "Special", ui.git_icons.branch .. " " }, { "dim", esc(r.branch) } } }
      end
      local str, w = ui.line(segments, bar)
      if w > width - 2 and #segments > 1 then
        str, w = ui.line({ segments[1] }, bar)
      end
      if w > width - 2 then return nil end
      return "%#BufferTabpageFill#  " .. str .. "%#BufferTabpageFill#" .. (" "):rep(width - 2 - w)
    end

    -- barbar fills the offset above a sidebar with its text padded by
    -- spaces; over the tree, put the header in its place.
    local render = require("barbar.ui.render")
    local set_tabline = render.set_tabline
    local click_end = "%0@barbar#events#main_click_handler@"
    render.set_tabline = function(s)
      if s then
        -- barbar emits the offset as several BufferOffset runs; join them.
        local n
        repeat
          s, n = s:gsub("(%%#BufferOffset#[^%%]*)%%#BufferOffset#", "%1")
        until n == 0
        s = s:gsub("%%#BufferOffset#([^%%]*)", function(text)
          if text:find("Explorer", 1, true) then
            local h = header(strwidth(text))
            if h then return h end
          end
          return "%#BufferOffset#" .. text
        end)
        -- The summary goes right after the buffers, where its room was made.
        local at = s:find(click_end, 1, true)
        if at and pending ~= "" then
          at = at + #click_end
          s = s:sub(1, at - 1) .. pending .. s:sub(at)
        end
      end
      return set_tabline(s)
    end

    local workspace = vim.api.nvim_create_augroup("barbar_workspace", { clear = true })
    local function update() vim.schedule(function() render.update() end) end
    vim.api.nvim_create_autocmd("User", { group = workspace, pattern = "GitInfoChanged", callback = update })
    vim.api.nvim_create_autocmd({ "DirChanged", "LspAttach", "LspDetach" }, { group = workspace, callback = update })

    schedule_barbar_highlights()
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = vim.api.nvim_create_augroup("barbar_follow_colorscheme", { clear = true }),
      callback = schedule_barbar_highlights,
    })

    -- Enhanced keybindings with better ergonomics
    local map = vim.keymap.set
    local opts = { noremap = true, silent = true }

    -- Buffer navigation
    map('n', '<A-,>', '<Cmd>BufferPrevious<CR>', opts)
    map('n', '<A-.>', '<Cmd>BufferNext<CR>', opts)
    
    -- Quick buffer switching (Alt+Number)
    for i = 1, 9 do
      map('n', '<A-'..i..'>', '<Cmd>BufferGoto '..i..'<CR>', opts)
    end
    map('n', '<A-0>', '<Cmd>BufferLast<CR>', opts)

    -- Buffer management
    map('n', '<A-p>', '<Cmd>BufferPin<CR>', opts)
    map('n', '<A-c>', '<Cmd>BufferClose<CR>', opts)
    map('n', '<A-x>', '<Cmd>BufferClose!<CR>', opts) -- Force close
    
    -- Buffer ordering
    map('n', '<A-<>', '<Cmd>BufferMovePrevious<CR>', opts)
    map('n', '<A->>', '<Cmd>BufferMoveNext<CR>', opts)

    -- Pick buffers visually
    map('n', '<A-b>', '<Cmd>BufferPick<CR>', opts)

    -- Close all but current/pinned
    map('n', '<A-C-a>', '<Cmd>BufferCloseAllButCurrentOrPinned<CR>', opts)
  end,
  
  -- Lazy loading optimization: only load barbar when we actually enter a buffer
  event = { "BufReadPre", "BufNewFile" },
}
