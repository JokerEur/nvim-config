-- which-key as a card in the same style as the `K` hover (lua/hover-card.lua)
-- and the pickers (lua/ui.lua): rounded border, breadcrumb title on the left,
-- key hints in the bottom border, tucked into the bottom-right corner.
--
--   ╭ 󱁐  › LSP ─────────────────────────────╮
--   │ f 󰆕 Format                            │
--   │ d 󱖫 Diagnostic details                │
--   ╰ ^d/^u scroll · ⌫ back · esc close ────╯
--
-- Colors live in ui.lua (WhichKey* links), so they follow the colorscheme.
local ui = require("ui")

-- Buffer-local mappings (LspAttach, gitsigns, treesitter-textobjects) would
-- otherwise all get the buffer's filetype icon (󰢱 in every Lua file). These
-- rules run before that fallback; the patterns only match those mappings so
-- plugin icons (neo-tree, snacks, …) are left alone. LSP glyphs come from
-- mini.icons' `lsp` set.
local icon_rules = {
	{ pattern = "parameter", cat = "lsp", name = "typeparameter" },
	{ pattern = "function", cat = "lsp", name = "function" },
	{ pattern = "class", cat = "lsp", name = "class" },
	{ pattern = "^rename", cat = "lsp", name = "variable" },
	{ pattern = "^code action", cat = "lsp", name = "event" },
	{ pattern = "^format", cat = "lsp", name = "operator" },
	{ pattern = "^definition", cat = "lsp", name = "function" },
	{ pattern = "^declaration", cat = "lsp", name = "constant" },
	{ pattern = "^implementation", cat = "lsp", name = "interface" },
	{ pattern = "^references", cat = "lsp", name = "reference" },
}
for _, p in ipairs({ "hunk", "blame", "^stage", "^reset buffer", "^diff", "word diff", "deleted lines", "line highlight" }) do
	icon_rules[#icon_rules + 1] = { pattern = p, cat = "filetype", name = "git" }
end

-- The card sits in the bottom-right corner, which is where neo-tree lives
-- (position = "right"), so it would cover the tree. When a neo-tree split
-- touches the right edge, shift the card left of it. which-key reads
-- `Config.win` on every render, so updating `col` is enough.
local function tree_offset()
	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local cfg = vim.api.nvim_win_get_config(win)
		if cfg.relative == "" and vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "neo-tree" then
			local width = vim.api.nvim_win_get_width(win)
			local col = vim.api.nvim_win_get_position(win)[2]
			if col + width >= vim.o.columns then
				return width + 1 -- + the window separator
			end
		end
	end
	return 0
end

return {
	"folke/which-key.nvim",
	event = "VeryLazy",
	opts = {
		preset = "helix",

		delay = function(ctx)
			return ctx.plugin and 0 or 400
		end,

		filter = function(mapping)
			return mapping.desc and mapping.desc ~= ""
		end,

		-- Groups not given an icon here get one from which-key's built-in rules
		-- (matched on the name: "Find", "Git", "Debug", …).
		spec = {
			{ "<leader>f", group = "Find" },
			{ "<leader>g", group = "Git" },
			{ "<leader>c", group = "Code" },
			{ "<leader>a",  group = "AI" },
			{ "<leader>aw", group = "AI suggestions" },
			{ "<leader>x", group = "Trouble", icon = { cat = "filetype", name = "trouble" } },
			{ "<leader>d", group = "Debug" },
			{ "<leader>t", group = "Terminal" },
			{ "<leader>u", group = "UI/Toggle" },
			{ "<leader>l", group = "LSP", icon = { icon = "\u{f013} ", color = "purple" } }, -- nf-fa-cog
			{ "<leader>h", group = "Hunk", icon = { cat = "filetype", name = "git" } },
			{ "<leader>ht", group = "Toggle", icon = { cat = "filetype", name = "git" } },
			{ "g",         group = "Goto" },
			{ "]",         group = "Next" },
			{ "[",         group = "Prev" },
		},

		win = {
			border = ui.border,
			-- min keeps the footer hints from clipping; max lets big groups
			-- spread into several columns instead of one long narrow list.
			width = { min = 42, max = 0.6 },
			height = { min = 4, max = 0.75 },
			padding = { 0, 1 },
			title = true,
			title_pos = "left",
			footer = ui.hints({ "^d/^u scroll", "⌫ back", "esc close" }),
			footer_pos = "left",
			wo = {
				winblend = 0,
			},
		},

		layout = {
			-- Per-column bounds: long descriptions get truncated rather than
			-- forcing everything back into a single column.
			width = { min = 30, max = 45 },
			spacing = 3,
		},

		icons = {
			breadcrumb = "›",
			separator = " ",
			-- Groups stand out by color (WhichKeyGroup) and icon, so no "+".
			group = "",
			mappings = true,
			colors = true,
			rules = icon_rules,
		},

		sort = { "local", "order", "group", "alphanum", "mod" },

		expand = 0,

		plugins = {
			marks = false,
			registers = false,
			spelling = { enabled = false },
			presets = {
				operators = false,
				motions = false,
				text_objects = false,
				windows = false,
				nav = false,
				z = false,
				g = false,
			},
		},

		show_help = false,
		-- The breadcrumb is already in the title.
		show_keys = false,

		disable = {
			ft = { "TelescopePrompt", "neo-tree", "alpha", "dashboard" },
			bt = { "terminal", "prompt" },
		},
	},
	config = function(_, opts)
		require("which-key").setup(opts)
		-- Look `win` up each time: which-key rebuilds its options table when it
		-- applies the preset (after setup returns).
		local function place()
			require("which-key.config").win.col = -(tree_offset() + 1)
		end
		vim.api.nvim_create_autocmd({ "WinEnter", "WinClosed", "WinResized", "BufWinEnter", "VimResized", "TabEnter" }, {
			group = vim.api.nvim_create_augroup("WhichKeyAvoidTree", { clear = true }),
			callback = function()
				-- WinClosed fires before the window is gone.
				vim.schedule(place)
			end,
		})
		place()
	end,
}
