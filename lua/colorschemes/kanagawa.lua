return {
	"rebelot/kanagawa.nvim",
	priority = 1000,
	config = function()
		require("kanagawa").setup({
			compile = true,
			undercurl = true,
			commentStyle = { italic = true },
			keywordStyle = { italic = true },
			statementStyle = { bold = true },
			transparent = false,
			terminalColors = true,
			theme = "dragon",
			overrides = function(colors)
				local theme = colors.theme
				return {
					LspInlayHint    = { fg = theme.ui.fg_dim, italic = true },
					-- cursorlineopt="number" — highlight only the number; make it pop
					CursorLineNr    = { fg = colors.palette.carpYellow, bold = true },

					-- Crisp, visible window separator
					WinSeparator    = { fg = "#2D4F67", bold = true },

					-- Floats with a slightly darker background and blue border
					NormalFloat     = { bg = theme.ui.bg_m3 },
					FloatBorder     = { fg = "#7E9CD8", bg = theme.ui.bg_m3 },
					FloatTitle      = { fg = "#7E9CD8", bg = theme.ui.bg_m3, bold = true },
					-- Telescope, which-key, … follow these via lua/ui.lua.
				}
			end,
		})

		-- The active colorscheme is applied centrally by lua/colorscheme.lua
		-- (which persists the user's choice), so we only register/compile here.
	end,
	init = function()
		vim.opt.background = "dark"
	end,
}
