-- Pickers live in lua/finder.lua; this spec wires the keys and draws every
-- Telescope window with the "card" layout and the shared style (lua/ui.lua).
return {
	-- Telescope Core
	{
		"nvim-telescope/telescope.nvim",
		tag = "0.1.8",
		dependencies = {
			"nvim-lua/plenary.nvim",
			"nvim-tree/nvim-web-devicons",
			{ "nvim-telescope/telescope-fzf-native.nvim", build = "make" },
			"nvim-telescope/telescope-ui-select.nvim",
		},
		cmd = "Telescope",
		keys = {
			{ "<leader>ff", function() require("finder").files() end, desc = "Find Files" },
			{ "<leader>fg", function() require("finder").grep() end, desc = "Live Grep" },
			{ "<leader>fg", function() require("finder").grep_selection() end, mode = "v", desc = "Live Grep (selection)" },
			{ "<leader>fb", function() require("finder").buffers() end, desc = "Find Buffers" },
			{ "<leader>fc", function() require("finder").commits() end, desc = "Git Commits" },
			{ "<leader>fw", function() require("finder").buffer_lines() end, desc = "Find word in current buffer" },
		},
		config = function()
			local telescope = require("telescope")
			local actions = require("telescope.actions")
			local finder = require("finder")
			local ui = require("ui")
			local trouble_ok, trouble_tel = pcall(require, "trouble.sources.telescope")
			local open_with_trouble = trouble_ok and trouble_tel.open or nil
			local add_to_trouble   = trouble_ok and trouble_tel.add  or nil

			local strategies = require("telescope.pickers.layout_strategies")
			strategies.card = finder.layout
			strategies.card_cursor = finder.layout_cursor

			-- Git-status badge colors, linked to existing highlight groups so
			-- they follow whatever colorscheme is active.
			for name, link in pairs({
				TelescopeGitAdd = "String",
				TelescopeGitChange = "DiagnosticWarn",
				TelescopeGitDelete = "DiagnosticError",
				TelescopeGitRename = "DiagnosticInfo",
				TelescopeGitUntracked = "Comment",
			}) do
				vim.api.nvim_set_hl(0, name, { link = link, default = true })
			end

			telescope.setup({
				defaults = {
					-- Docked to the bottom, full width: easier to keep an eye
					-- on while typing than a centered popup.
					layout_strategy = "card",
					layout_config = {
						height = 0.5,
						preview_width = 0.5,
						preview_cutoff = 100,
					},

					prompt_prefix = ui.icons.prompt,
					selection_caret = ui.icons.caret,
					entry_prefix = "  ",
					multi_icon = "+ ",
					initial_mode = "insert",
					sorting_strategy = "ascending",
					results_title = false,
					dynamic_preview_title = true,
					get_status_text = finder.status_text,

					-- Essential mappings
					mappings = {
						i = {
							["<C-j>"] = actions.move_selection_next,
							["<C-k>"] = actions.move_selection_previous,
							["<C-c>"] = actions.close,
							["<Esc>"] = actions.close,
							["<CR>"] = actions.select_default,
							["<C-x>"] = actions.select_horizontal,
							["<C-v>"] = actions.select_vertical,
							["<C-d>"] = actions.preview_scrolling_down,
							["<C-u>"] = actions.preview_scrolling_up,
							["<C-t>"] = open_with_trouble,
							["<C-a>"] = add_to_trouble,
						},
						n = {
							["q"] = actions.close,
							["<CR>"] = actions.select_default,
							["<C-t>"] = open_with_trouble,
							["<C-a>"] = add_to_trouble,
						},
					},

					-- File handling
					file_ignore_patterns = {
						"node_modules/",
						".git/",
						"target/",
						"build/",
						"dist/",
					},
					path_display = { "truncate" },

					-- Fast grep configuration
					vimgrep_arguments = {
						"rg",
						"--color=never",
						"--no-heading",
						"--with-filename",
						"--line-number",
						"--column",
						"--smart-case",
						"--hidden",
						"--glob=!.git/",
					},

					preview = {
						timeout = 80,
						treesitter = true,
					},
					color_devicons = true,
					set_env = { ["COLORTERM"] = "truecolor" },
					winblend = 0,
				},

				extensions = {
					fzf = {
						fuzzy = true,
						override_generic_sorter = true,
						override_file_sorter = true,
						case_mode = "smart_case",
					},
					["ui-select"] = { ui.telescope_select() },
				},
			})

			-- Load extensions
			telescope.load_extension("fzf")
			telescope.load_extension("ui-select")
		end,
	},
}
