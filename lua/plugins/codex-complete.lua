return {
	"joegoggin/codex-complete.nvim",
	enabled = false, -- Local Sweep completions are provided by cursortab.nvim.
	main = "codex_complete",
	opts = function()
		-- Keep automatic suggestions in Markdown alongside the default code filetypes.
		local filetypes = require("codex_complete.config").defaults().filetypes
		table.insert(filetypes.allow, "markdown")
		filetypes.deny = vim.tbl_filter(function(ft)
			return ft ~= "markdown"
		end, filetypes.deny)

		return {
			filetypes = filetypes,
			keymaps = {
				accept = "<C-CR>",
				dismiss = "<C-]>",
				toggle = "<leader>awt",
				comment_trigger = "<leader>awc",
				select_model = "<leader>awm",
				select_effort = "<leader>awr",
			},
		}
	end,
}
