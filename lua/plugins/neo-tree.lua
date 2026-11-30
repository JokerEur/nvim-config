return {
	"nvim-neo-tree/neo-tree.nvim",
	branch = "v3.x",
	dependencies = {
		"nvim-lua/plenary.nvim",
		"nvim-tree/nvim-web-devicons",
		"MunifTanjim/nui.nvim",
	},
	cmd = "Neotree",
	keys = {
		{ "<C-n>",     ":Neotree filesystem reveal right<CR>", desc = "Toggle NeoTree" },
		{ "<leader>e", ":Neotree filesystem reveal right<CR>", desc = "Toggle NeoTree" },
	},
	init = function()
		vim.g.neo_tree_remove_legacy_commands = 1

		-- Auto-open NeoTree when starting nvim with a directory
		if vim.fn.argc() == 1 then
			local stat = vim.uv.fs_stat(vim.fn.argv(0))
			if stat and stat.type == "directory" then
				require("neo-tree")
			end
		end
	end,
	config = function()
		-- Enhanced diagnostic signs with better icons
		vim.fn.sign_define("DiagnosticSignError", { text = "", texthl = "DiagnosticSignError" })
		vim.fn.sign_define("DiagnosticSignWarn", { text = "", texthl = "DiagnosticSignWarn" })
		vim.fn.sign_define("DiagnosticSignInfo", { text = "", texthl = "DiagnosticSignInfo" })
		vim.fn.sign_define("DiagnosticSignHint", { text = "󰌵", texthl = "DiagnosticSignHint" })

		-- `K` / `i`: the info card beside the tree, like `K` in code.
		local info_card = { function() require("tree-card").toggle() end, desc = "info card" }

		require("neo-tree").setup({
			-- Only the file tree: buffers are in the tabline, git in the
			-- statusline, the tree's winbar and `<leader>g`.
			sources = { "filesystem" },

			open_files_do_not_replace_types = { "terminal", "Trouble", "qf", "Outline" },

			popup_border_style = require("ui").border,
			sort_case_insensitive = true,

			enable_git_status = true,
			enable_diagnostics = true,
			enable_modified_markers = true,
			use_default_mappings = false,

			close_if_last_window = true,

			event_handlers = {
				-- `nvim .`: the hijack puts an empty [No Name] buffer in place of
				-- the directory, and neo-tree opens files with bufadd + :buffer,
				-- so Vim never reuses it the way `:edit` would. Drop it once a
				-- file replaces it (only if still empty, unnamed and hidden).
				{
					event = "file_opened",
					handler = function()
						local prev = vim.fn.bufnr("#")
						if prev < 1 or prev == vim.api.nvim_get_current_buf() then return end
						local bo = vim.bo[prev]
						if bo.buflisted and bo.buftype == "" and not bo.modified
							and vim.api.nvim_buf_get_name(prev) == ""
							and vim.api.nvim_buf_line_count(prev) == 1
							and vim.api.nvim_buf_get_lines(prev, 0, 1, false)[1] == ""
							and #vim.fn.win_findbuf(prev) == 0
						then
							pcall(vim.api.nvim_buf_delete, prev, {})
						end
					end,
				},
			},

			-- The winbar shows the root folder (lua/tree-card.lua), so the
			-- first line of the tree is not spent on it.
			hide_root_node = true,

			default_component_configs = {
				container = {
					enable_character_fade = true,
				},
				indent = {
					indent_size = 2,
					padding = 1,
					with_markers = true,
					indent_marker = "│",
					last_indent_marker = "└",
					highlight = "NeoTreeIndentMarker",
					with_expanders = false,
					expander_collapsed = "",
					expander_expanded = "",
					expander_highlight = "NeoTreeExpander",
				},
				icon = {
					folder_closed = "\u{E5FF}",
					folder_open = "\u{E5FE}",
					folder_empty = "󰜌",
					folder_empty_open = "󰜌",
					default = "󰈚",
					highlight = "NeoTreeFileIcon"
				},
				modified = {
					symbol = "",
					highlight = "NeoTreeModified",
				},
				name = {
					trailing_slash = false,
					use_git_status_colors = true,
					highlight = "NeoTreeFileName",
				},
				git_status = {
					symbols = {
						added     = "",
						modified  = "",
						deleted   = "",
						renamed   = "➜",
						untracked = "",
						ignored   = "",
						unstaged  = "󰅙",
						staged    = "",
						conflict  = "",
					}
				},
				diagnostics = {
					symbols = {
						hint  = "󰌵",
						info  = "",
						warn  = "",
						error = "",
					},
				},
				file_size = {
					enabled = true,
					required_width = 64,
				},
				last_modified = {
					enabled = true,
					required_width = 88,
				},
				created = {
					enabled = false,
				},
				symlink_target = {
					enabled = true,
				},
			},

			-- Filesystem configuration
			filesystem = {
				hijack_netrw_behavior = "open_default",
				bind_to_cwd = true,
				follow_current_file = {
					enabled = true,
					leave_dirs_open = false,
				},
				use_libuv_file_watcher = true,
				group_empty_dirs = true,

				window = {
					position = "right",
					width = 40,
					mappings = {
						-- Navigation
						["<space>"] = "toggle_node",
						["<2-LeftMouse>"] = "open",
						["<cr>"] = "open",
						["l"] = "open",
						["h"] = "close_node",
						["H"] = "navigate_up",
						["."] = "set_root",
						["<bs>"] = "navigate_up",
						-- Open modes
						["S"] = "open_split",
						["s"] = "open_vsplit",
						["t"] = "open_tabnew",
						["P"] = { "toggle_preview", config = { use_float = true, use_image_nvim = false } },
						-- File operations
						["a"] = { "add", config = { show_path = "relative" } },
						["A"] = "add_directory",
						["d"] = "delete",
						["r"] = "rename",
						["y"] = "copy_to_clipboard",
						["x"] = "cut_to_clipboard",
						["p"] = "paste_from_clipboard",
						["c"] = { "copy", config = { show_path = "relative" } },
						["m"] = { "move", config = { show_path = "relative" } },
						-- Info & search
						["K"] = info_card,
						["i"] = info_card,
						["f"] = "fuzzy_finder",
						["F"] = "fuzzy_finder_directory",
						["#"] = "fuzzy_sorter",
						["/"] = "filter_on_submit",
						["<esc>"] = "clear_filter",
						-- Window & view
						["q"] = "close_window",
						["R"] = "refresh",
						["?"] = "show_help",
						["zh"] = "toggle_hidden",
						-- Sort
						["oc"] = { "order_by_created", nowait = false },
						["od"] = { "order_by_diagnostics", nowait = false },
						["om"] = { "order_by_modified", nowait = false },
						["on"] = { "order_by_name", nowait = false },
						["os"] = { "order_by_size", nowait = false },
						["ot"] = { "order_by_type", nowait = false },
					}
				},
				filtered_items = {
					visible = true,
					hide_dotfiles = false,
					hide_gitignored = true,
					hide_by_name = {
						"node_modules",
						".git",
						"dist",
						"build",
						"target",
					},
					never_show = {
						".DS_Store",
						"thumbs.db",
					},
				},
				renderers = {
					directory = {
						{ "indent" },
						{ "icon" },
						{ "current_filter" },
						{ "name", use_git_status_colors = true },
						{ "diagnostics", zindex = 20 },
						{ "git_status", zindex = 10 },
					},
					file = {
						{ "indent" },
						{ "icon" },
						{ "name", use_git_status_colors = true },
						{ "diagnostics", zindex = 20 },
						{ "git_status", zindex = 10 },
					},
					symlink = {
						{ "indent" },
						{ "icon", default = "" },
						{ "name", use_git_status_colors = true },
						{ "symlink_target", highlight = "NeoTreeSymbolicLinkTarget" },
					},
				},
			},

			-- Global window config (popups and floats of the tree)
			window = {
				position = "right",
				width = 40,
				mappings = {
					["<space>"] = "toggle_node",
					["<2-LeftMouse>"] = "open",
					["<cr>"] = "open",
					["l"] = "open",
					["h"] = "close_node",
					["S"] = "open_split",
					["s"] = "open_vsplit",
					["t"] = "open_tabnew",
					["P"] = { "toggle_preview", config = { use_float = true } },
					["C"] = "close_node",
					["a"] = "add",
					["d"] = "delete",
					["r"] = "rename",
					["y"] = "copy_to_clipboard",
					["x"] = "cut_to_clipboard",
					["p"] = "paste_from_clipboard",
					["c"] = "copy",
					["m"] = "move",
					["K"] = info_card,
					["i"] = info_card,
					["q"] = "close_window",
					["R"] = "refresh",
					["?"] = "show_help",
				}
			},
		})

		-- With hide_root_node, revealing the root itself (e.g. `nvim .`, where
		-- the current buffer is the directory) loops forever: the root has no
		-- line, so focus_node -> expand_to_node -> render_tree ->
		-- position.restore -> focus_node again, until "stack overflow". Refuse
		-- the nested call; the outer one then gives up cleanly.
		local renderer = require("neo-tree.ui.renderer")
		local focus_node = renderer.focus_node
		local focusing = false
		renderer.focus_node = function(...)
			if focusing then return false end
			focusing = true
			local ok, res = pcall(focus_node, ...)
			focusing = false
			if not ok then error(res, 0) end
			return res
		end

		-- =====================================================================
		-- Follow the active colorscheme.
		--
		-- Rather than hardcoding one theme's palette (which looked wrong under
		-- moonfly and the light kanagawa-lotus), derive neo-tree's colors from
		-- standard highlight groups every scheme defines (GitSigns*, Directory,
		-- Function, Comment, Diagnostic*). Loading a scheme wipes custom
		-- highlights, so re-apply on every ColorScheme (and once now).
		-- =====================================================================
		local function hl(name, attr)
			local ok, h = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
			if not ok or not h then return nil end
			local v = h[attr]
			if type(v) ~= "number" then return nil end
			return string.format("#%06x", v)
		end

		local function pick(attr, groups, fallback)
			for _, g in ipairs(groups) do
				local c = hl(g, attr)
				if c then return c end
			end
			return fallback
		end

		local function apply_neotree_highlights()
			local dir       = pick("fg", { "Directory", "Title", "Function" }, "#7E9CD8")
			local accent    = pick("fg", { "Function", "Directory" }, "#7E9CD8")
			local special   = pick("fg", { "Special", "Type", "Constant" }, "#6A9589")
			local dim        = pick("fg", { "Comment", "NonText" }, "#727169")
			local dimmer     = pick("fg", { "NonText", "Comment" }, dim)
			-- Intuitive, high-contrast git palette so file status is obvious at a
			-- glance: GREEN = new/added, ORANGE/YELLOW = modified, RED = deleted.
			-- We deliberately source "modified" from a warning (yellow) group
			-- rather than GitSignsChange, because some schemes (moonfly) make
			-- GitSignsChange blue — which reads like an ordinary, unchanged file.
			local git_add   = pick("fg", { "GitSignsAdd", "diffAdded", "Added", "String" }, "#8CC85F")
			local git_chg   = pick("fg", { "DiagnosticWarn", "WarningMsg", "GitSignsChange" }, "#E0AF68")
			local git_del   = pick("fg", { "GitSignsDelete", "diffRemoved", "Removed", "ErrorMsg" }, "#F7768E")
			local untracked = pick("fg", { "GitSignsAdd", "diffAdded", "String" }, "#8CC85F")
			local renamed   = pick("fg", { "Function", "GitSignsChange", "Type" }, "#7FB4CA")
			local warn      = pick("fg", { "DiagnosticWarn", "WarningMsg" }, "#E0AF68")
			local err       = pick("fg", { "DiagnosticError", "ErrorMsg" }, "#F7768E")

			-- Base: the tree sits on the float background, like the cards.
			vim.api.nvim_set_hl(0, "NeoTreeNormal", { link = "NormalFloat" })
			vim.api.nvim_set_hl(0, "NeoTreeNormalNC", { link = "NormalFloat" })
			vim.api.nvim_set_hl(0, "NeoTreeEndOfBuffer", { fg = hl("NormalFloat", "bg") or hl("Normal", "bg") })
			vim.api.nvim_set_hl(0, "NeoTreeCursorLine", { link = "CursorLine" })
			vim.api.nvim_set_hl(0, "NeoTreeIndentMarker", { fg = dimmer })
			vim.api.nvim_set_hl(0, "NeoTreeExpander", { fg = dim })
			vim.api.nvim_set_hl(0, "NeoTreeVertSplit", { link = "VertSplit" })
			vim.api.nvim_set_hl(0, "NeoTreeWinSeparator", { link = "WinSeparator" })
			vim.api.nvim_set_hl(0, "NeoTreeFloatBorder", { link = "FloatBorder" })
			-- File info
			vim.api.nvim_set_hl(0, "NeoTreeRootName", { fg = dir, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeFileNameOpened", { fg = accent, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeSymbolicLinkTarget", { fg = special, italic = true })
			-- Git status colors. Changed entries are BOLD so they stand out from
			-- the neutral (gray) unchanged files. New files are italic to tell
			-- "brand new / untracked" apart from "modified".
			vim.api.nvim_set_hl(0, "NeoTreeGitAdded", { fg = git_add, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitModified", { fg = git_chg, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitDeleted", { fg = git_del, bold = true, strikethrough = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitRenamed", { fg = renamed, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitUntracked", { fg = untracked, italic = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitIgnored", { fg = dim, italic = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitUnstaged", { fg = warn, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitStaged", { fg = git_add, bold = true })
			vim.api.nvim_set_hl(0, "NeoTreeGitConflict", { fg = err, bold = true, underline = true })
			-- Dim metadata
			vim.api.nvim_set_hl(0, "NeoTreeFileSize", { fg = dimmer })
			vim.api.nvim_set_hl(0, "NeoTreeLastModified", { fg = dimmer })
		end

		vim.api.nvim_create_autocmd("ColorScheme", {
			group = vim.api.nvim_create_augroup("neotree_follow_colorscheme", { clear = true }),
			callback = apply_neotree_highlights,
		})
		apply_neotree_highlights()

		-- Auto-open NeoTree when nvim starts with a directory
		vim.api.nvim_create_autocmd("VimEnter", {
			callback = function(data)
				local directory = vim.fn.isdirectory(data.file) == 1
				if not directory then
					return
				end
				vim.cmd.cd(data.file)
				require("neo-tree.command").execute({
					source = "filesystem",
					position = "right",
					toggle = true,
					dir = vim.uv.cwd(),
				})
			end,
		})

		-- Info card (`K`) and the winbar title.
		require("tree-card").setup()
		-- Prompts, filter, preview and `?` in the card style; cursor caret.
		require("tree-popups").setup()
	end,
}
