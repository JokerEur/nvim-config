-- `gr`: VS Code-style "Peek References". A float opens under the cursor with
-- the referencing code (with context, editable) on the left and every
-- reference grouped by file on the right. Styled like the `K` card by
-- lua/glance-card.lua.
return {
	"DNLHC/glance.nvim",
	cmd = "Glance",
	opts = {
		height = 20,
		list = {
			position = "right",
			width = 0.35,
		},
		-- Show every file's references right away instead of folded groups.
		folds = {
			folded = false,
		},
		-- Reserves the rows for the box's top/bottom lines; glance-card draws them.
		border = {
			enable = true,
		},
		-- Titles go in the box border instead.
		winbar = {
			enable = false,
		},
		-- Float colors come from glance-card.
		theme = {
			enable = false,
		},
	},
	config = function(_, opts)
		require("glance").setup(opts)
		require("glance-card").setup()
	end,
}
