-- GitHub Copilot ghost-text suggestions via copilot.lua (Copilot Free plan
-- works). Replaces neocodeium, which stopped working when Codeium/Windsurf
-- shut down server access (Nov 2026).
--
-- First run: `:Copilot auth` and sign in with GitHub.
return {
	"zbirenbaum/copilot.lua",
	cmd = "Copilot",
	event = "VeryLazy",
	config = function()
		require("copilot").setup({
			-- Ghost text only; no side panel.
			panel = { enabled = false },
			suggestion = {
				enabled = true,
				auto_trigger = true,
				-- <Tab> belongs to the luasnip jump/expand mapping in nvim-cmp
				-- (complitions.lua), so accept lives on <C-CR>.
				keymap = {
					accept = "<C-CR>",
					accept_word = false,
					accept_line = "<A-a>",
					next = "<A-]>",
					prev = "<A-[>",
					dismiss = "<C-]>",
				},
			},
			-- Pickers/UI buffers (Telescope, neo-tree, lazy, mason, help, qf) are
			-- already skipped by the default should_attach, which ignores
			-- unlisted buffers and special buftypes.
			filetypes = {
				markdown = true,
				yaml = true,
				gitcommit = false,
				gitrebase = false,
				["."] = false,
			},
		})

		-- Feed the in-flight state to lualine and redraw the moment it changes.
		require("copilot.status").register_status_notification_handler(function(data)
			local pending = data.status == "InProgress"
			if vim.g.copilot_pending ~= pending or vim.g.copilot_status ~= data.status then
				vim.g.copilot_pending = pending
				vim.g.copilot_status = data.status
				vim.schedule(function()
					vim.cmd("redrawstatus")
				end)
			end
		end)

		vim.keymap.set("n", "<leader>awt", function()
			require("copilot.suggestion").toggle_auto_trigger()
		end, { desc = "Toggle AI suggestions" })
	end,
}
