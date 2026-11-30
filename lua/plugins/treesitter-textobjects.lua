return {
	"nvim-treesitter/nvim-treesitter-textobjects",
	branch = "master", -- matches nvim-treesitter's own "master" (legacy configs API)
	dependencies = { "nvim-treesitter/nvim-treesitter" },
	event = { "BufReadPost", "BufNewFile" },
	config = function()
		require("nvim-treesitter.configs").setup({
			textobjects = {
				select = {
					enable = true,
					lookahead = true, -- jump forward to the next match if not inside one
					keymaps = {
						["af"] = { query = "@function.outer", desc = "Select around function" },
						["if"] = { query = "@function.inner", desc = "Select inside function" },
						["ac"] = { query = "@class.outer", desc = "Select around class" },
						["ic"] = { query = "@class.inner", desc = "Select inside class" },
						["ap"] = { query = "@parameter.outer", desc = "Select around parameter" },
						["ip"] = { query = "@parameter.inner", desc = "Select inside parameter" },
					},
					include_surrounding_whitespace = false,
				},

				move = {
					enable = true,
					set_jumps = true, -- record jumps in the jumplist (<C-o>/<C-i> to retrace)
					goto_next_start = {
						["]m"] = { query = "@function.outer", desc = "Next function start" },
						["]]"] = { query = "@class.outer", desc = "Next class start" },
					},
					goto_next_end = {
						["]M"] = { query = "@function.outer", desc = "Next function end" },
						["]["] = { query = "@class.outer", desc = "Next class end" },
					},
					goto_previous_start = {
						["[m"] = { query = "@function.outer", desc = "Previous function start" },
						["[["] = { query = "@class.outer", desc = "Previous class start" },
					},
					goto_previous_end = {
						["[M"] = { query = "@function.outer", desc = "Previous function end" },
						["[]"] = { query = "@class.outer", desc = "Previous class end" },
					},
				},

				swap = {
					enable = true,
					swap_next = {
						["<leader>cs"] = { query = "@parameter.inner", desc = "Swap with next parameter" },
					},
					swap_previous = {
						["<leader>cS"] = { query = "@parameter.inner", desc = "Swap with previous parameter" },
					},
				},
			},
		})
	end,
}
