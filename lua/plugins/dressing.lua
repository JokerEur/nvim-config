-- vim.ui.input / vim.ui.select in the shared style (lua/ui.lua): rounded box,
-- title on the left, selects drawn as the Telescope card at the cursor.
return {
    "stevearc/dressing.nvim",
    event = "VeryLazy",
    opts = {
        input = {
            default_prompt = "❯ ",
            border = require("ui").border,
            title_pos = "left",
            prefer_width = 0.4,
            win_options = {
                winblend = 0,
            },
        },
        select = {
            backend = { "telescope", "builtin" },
            telescope = require("ui").telescope_select(),
            builtin = {
                border = require("ui").border,
                win_options = { winblend = 0 },
            },
        },
    },
}
