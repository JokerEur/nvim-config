return {
    {
        "nwiizo/codex.nvim",
        opts = {
            focus_after_send = true,
            terminal = {
                auto_close = false,
                hide_keys = { "<C-q>" },
                normal_mode_keys = { "<Esc><Esc>" },
            },
            selection = { enabled = false },
        },
        cmd = {
            "Codex",
            "CodexOpen",
            "CodexFocus",
            "CodexResume",
            "CodexContinue",
            "CodexSendText",
            "CodexAddVisual",
            "CodexAdd",
            "CodexTreeAdd",
            "CodexDiff",
        },
        keys = {
            { "<leader>ac", "<cmd>Codex<cr>", desc = "Toggle Codex" },
            { "<leader>af", "<cmd>CodexFocus<cr>", desc = "Focus Codex" },
            { "<leader>ar", "<cmd>CodexResume<cr>", desc = "Resume Codex" },
            { "<leader>aC", "<cmd>CodexContinue<cr>", desc = "Continue Codex" },
            { "<leader>am", "<cmd>CodexSendText! /model<cr>", desc = "Insert /model in Codex" },

            -- Context: add files
            { "<leader>ab", "<cmd>CodexAdd<cr>", desc = "Add current buffer" },
            {
                "<leader>aB",
                function()
                    local paths = {}
                    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
                        if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buflisted then
                            local name = vim.api.nvim_buf_get_name(buf)
                            if name ~= "" and vim.fn.filereadable(name) == 1 then
                                paths[#paths + 1] = name
                            end
                        end
                    end
                    if #paths > 0 then
                        require("codex").add_paths(paths, "buffers")
                    end
                end,
                desc = "Add all open buffers",
            },
            {
                "<leader>ag",
                function()
                    local diff = vim.fn.system({ "git", "diff", "--no-ext-diff", "--no-color", "HEAD" })
                    if vim.v.shell_error ~= 0 then
                        diff = vim.fn.system({ "git", "diff", "--no-ext-diff", "--no-color", "--cached" })
                    end
                    if vim.v.shell_error ~= 0 or diff == "" then
                        vim.notify("No git diff found", vim.log.levels.WARN)
                        return
                    end
                    local tmp = vim.fn.tempname() .. ".diff"
                    vim.fn.writefile(vim.split(diff, "\n"), tmp)
                    require("codex").add(tmp)
                end,
                desc = "Add git diff to Codex",
            },

            -- Add visual selection to the Codex composer
            { "<leader>as", ":<C-u>CodexAddVisual<cr>", mode = "x", desc = "Add selection to Codex" },
            {
                "<leader>as",
                "<cmd>CodexTreeAdd<cr>",
                desc = "Add file",
                ft = { "NvimTree", "neo-tree", "oil", "minifiles", "netrw" },
            },

            -- Diff review
            { "<leader>aa", "<cmd>CodexDiff<cr>", desc = "Show Codex diff" },
            { "<leader>ad", "<cmd>CodexOpen<cr>", desc = "Open Codex to review approvals" },
        },
    },
}
