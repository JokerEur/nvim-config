return {
	"cursortab/cursortab.nvim",
	lazy = false,
	build = "cd server && go build",
	opts = {
		contribute_data = false,
		provider = {
			type = "sweep",
			url = "http://127.0.0.1:8000",
			model = "sweep-next-edit-1.5b",
		},
		behavior = {
			text_change_debounce = 25,
			idle_completion_delay = 250,
			cursor_prediction = { enabled = true },
		},
		keymaps = {
			accept = "<C-CR>",
			partial_accept = "<M-l>",
			trigger = "<M-s>",
		},
		ui = { jump = { text = " Ctrl+Enter " } },
	},
	keys = {
		{ "<leader>awt", "<cmd>CursortabToggle<cr>", desc = "Toggle AI suggestions" },
	},
}
