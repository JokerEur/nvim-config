-- Problems panel behaviour (scope, item layout, winbar, keys) lives in
-- lua/problems-panel.lua; this file wires it into Trouble.
local panel = require("problems-panel")

local diagnostic_keys = { K = panel.actions.details, a = panel.actions.fix, y = panel.actions.yank }

return {
	"folke/trouble.nvim",
	cmd = { "Trouble", "Problems", "ProblemsRescan" },
	keys = {
		{ "<leader>E", "<cmd>Problems<cr>", desc = "Problems (project errors)" },
		{ "<leader>xp", "<cmd>Problems<cr>", desc = "Problems (project errors)" },
		{ "<leader>xP", "<cmd>ProblemsRescan<cr>", desc = "Rescan project problems" },
		{ "<leader>xx", "<cmd>Problems<cr>", desc = "Problems (project errors)" },
		{ "<leader>xd", "<cmd>Trouble diagnostics toggle focus=true<cr>", desc = "Diagnostics (open buffers)" },
		{ "<leader>xX", "<cmd>Trouble diagnostics toggle filter.buf=0 focus=true<cr>", desc = "Buffer Diagnostics" },
		{ "<leader>xs", "<cmd>Trouble symbols toggle focus=true<cr>", desc = "Symbols (Trouble)" },
		{ "<leader>xl", "<cmd>Trouble lsp toggle focus=true<cr>", desc = "LSP Definitions/References" },
		{ "<leader>xq", "<cmd>Trouble qflist toggle focus=true<cr>", desc = "Quickfix List" },
		{ "<leader>xL", "<cmd>Trouble loclist toggle focus=true<cr>", desc = "Location List" },
		{ "[q", function() require("trouble").prev({ skip_groups = true, jump = true }) end, desc = "Prev Trouble Item" },
		{ "]q", function() require("trouble").next({ skip_groups = true, jump = true }) end, desc = "Next Trouble Item" },
	},
	opts = {
		auto_close = true,
		auto_preview = true,
		auto_refresh = true,
		focus = true,
		follow = true,
		indent_guides = true,
		multiline = true,
		pinned = false,
		formatters = {
			-- "12:5" — compact position for the narrow panels.
			loc = function(ctx)
				return { text = ctx.item.pos[1] .. ":" .. (ctx.item.pos[2] + 1), hl = "LineNr" }
			end,
			-- Folder relative to the project, so same-named files (mod.rs,
			-- index.ts, ...) can be told apart. Nothing for files at the root.
			reldir = function(ctx)
				local dir = vim.fn.fnamemodify(ctx.item.dirname, ":p:~:.")
				if dir == "" or dir == "./" then
					return
				end
				return { text = dir:gsub("/$", ""), hl = "Comment" }
			end,
			-- Problems panel item: message, the code it's about, position + source.
			problem = panel.format,
		},
		warn_no_results = true,
		open_no_results = false,
		win = {
			type = "split",
			position = "bottom",
			size = { height = 12 },
		},
		preview = {
			type = "main",
			scratch = true,
		},
		icons = {
			indent = {
				top = "│ ",
				middle = "├╴",
				last = "└╴",
				fold_open = " ",
				fold_closed = " ",
				ws = "  ",
			},
		},
		modes = {
			diagnostics = {
				groups = {
					{ "filename", format = "{file_icon} {basename:Title} {reldir} {count}" },
				},
				format = "{severity_icon} {loc} {message:md} {item.source} {code}",
				keys = diagnostic_keys,
			},
			-- VS Code-style Problems panel: every diagnostic in the project, grouped
			-- by file, docked on the left (neo-tree lives on the right). Stays open
			-- even when the project is clean. See lua/workspace-diagnostics.lua.
			problems = {
				mode = "diagnostics",
				auto_close = false,
				open_no_results = true,
				warn_no_results = false,
				focus = true,
				-- Errors by default; `s` widens it to warnings, then everything.
				filter = {
					panel.in_scope,
				},
				sort = { "severity", "filename", "pos", "message" },
				groups = {
					{ "filename", format = "{file_icon} {basename:Title} {reldir} {count}" },
				},
				format = "{severity_icon} {problem}",
				win = {
					type = "split",
					position = "left",
					-- Must be a plain number: trouble's split code mishandles a
					-- { width = n } table when position is "left".
					size = 50,
					wo = {
						-- Messages are pre-wrapped by the `problem` formatter; soft-wrap
						-- only kicks in if the panel is resized narrower.
						wrap = true,
						linebreak = true,
						breakindent = true,
						breakindentopt = "shift:6",
						-- Counts in scope, hidden warnings, indexing progress and
						-- the current scope (lua/problems-panel.lua).
						winbar = "%!v:lua.require'problems-panel'.winbar()",
					},
				},
				keys = vim.tbl_extend("force", diagnostic_keys, { s = panel.actions.scope }),
			},
			symbols = {
				focus = true,
				win = { position = "right", size = { width = 0.3 } },
			},
			lsp = {
				groups = {
					{ "filename", format = "{file_icon} {basename:Title} {count}" },
				},
			},
		},
		keys = {
			["?"] = "help",
			r = "refresh",
			R = "toggle_refresh",
			q = "close",
			o = "jump_close",
			["<esc>"] = "cancel",
			["<cr>"] = "jump",
			["<2-leftmouse>"] = "jump",
			["<c-s>"] = "jump_split",
			["<c-v>"] = "jump_vsplit",
			p = "preview",
			P = "toggle_preview",
			K = "hover",
			zm = "fold_close_all",
			zM = "fold_close_all",
			zr = "fold_open_all",
			zR = "fold_open_all",
			za = "fold_toggle",
			["<tab>"] = "fold_toggle",
			zA = "fold_toggle_recursive",
			j = "next",
			k = "prev",
			gg = "first",
			G = "last",
			["<c-f>"] = "filter",
			-- Cycle a severity filter (all → error → warning → info → hint).
			-- Trouble has no built-in "toggle_severity" action.
			s = {
				action = function(view)
					local f = view:get_filter("severity")
					local severity = ((f and f.filter.severity or 0) + 1) % 5
					view:filter({ severity = severity }, {
						id = "severity",
						template = "{hl:Title}Filter:{hl} {severity}",
						del = severity == 0,
					})
				end,
				desc = "Toggle severity filter",
			},
		},
	},
	config = function(_, opts)
		require("trouble").setup(opts)

		vim.api.nvim_create_user_command("Problems", function()
			require("workspace-diagnostics").enable()
			require("trouble").toggle("problems")
		end, { desc = "Toggle project-wide Problems panel" })

		vim.api.nvim_create_user_command("ProblemsRescan", function()
			require("workspace-diagnostics").rescan()
			vim.notify("Rescanning project for problems…")
		end, { desc = "Re-index project files for diagnostics" })
	end,
}
