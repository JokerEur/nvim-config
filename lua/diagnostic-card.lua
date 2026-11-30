-- Rich "diagnostic card" float for the problems on the cursor line.
--
-- Instead of the bare message, every diagnostic gets a header (severity, source,
-- error code, position), its full message, the related locations the server
-- attached (e.g. "first borrow occurs here"), a docs link when the server
-- provides one, and a footer telling how many code actions can fix it.
--
-- Press the open keymap again to jump into the card (scroll, yank, `gx` on the
-- docs link); `q` closes it.

local M = {}

local ns = vim.api.nvim_create_namespace("diagnostic_card")
local sev = vim.diagnostic.severity

local MAX_WIDTH = 90
local MIN_WIDTH = 40
local FIX_ICON = "\u{f0eb}" -- nf-fa-lightbulb_o

local SEVERITY = {
    [sev.ERROR] = { label = "Error", hl = "DiagnosticError" },
    [sev.WARN] = { label = "Warning", hl = "DiagnosticWarn" },
    [sev.INFO] = { label = "Info", hl = "DiagnosticInfo" },
    [sev.HINT] = { label = "Hint", hl = "DiagnosticHint" },
}

-- Reuse the sign icons from vim.diagnostic.config() so the card always matches
-- the sign column.
function M.icon(severity)
    local signs = vim.diagnostic.config().signs
    local text = type(signs) == "table" and signs.text and signs.text[severity]
    return text and vim.trim(text) or "●"
end

function M.code(d)
    local code = d.code
    if code == nil and d.user_data and d.user_data.lsp then
        code = d.user_data.lsp.code
    end
    return code ~= nil and tostring(code) or nil
end

-- "rust-analyzer · E0308" (or just one of them, or nil)
function M.origin(d)
    local parts = {}
    -- lua_ls reports its source as "Lua Diagnostics." — drop the stray period.
    local source = d.source and vim.trim(d.source):gsub("%.$", "")
    if source and source ~= "" then
        parts[#parts + 1] = source
    end
    local code = M.code(d)
    if code then
        parts[#parts + 1] = code
    end
    return #parts > 0 and table.concat(parts, " · ") or nil
end

-- Diagnostics that start on `lnum`; if none, those whose range spans it.
local function line_diagnostics(bufnr, lnum)
    local all = vim.diagnostic.get(bufnr)
    local here = vim.tbl_filter(function(d)
        return d.lnum == lnum
    end, all)
    if #here == 0 then
        here = vim.tbl_filter(function(d)
            return d.lnum <= lnum and lnum <= (d.end_lnum or d.lnum)
        end, all)
    end
    table.sort(here, function(a, b)
        if a.severity ~= b.severity then
            return a.severity < b.severity
        end
        return a.col < b.col
    end)
    return here
end

-- Collects lines plus their highlight ranges. `chunks` are { text, hl? } pairs.
local function new_builder()
    local b = { lines = {}, hls = {}, rules = {} }

    function b:add(chunks)
        local row, text = #self.lines, ""
        for _, c in ipairs(chunks) do
            if c[2] then
                self.hls[#self.hls + 1] = { row, #text, #text + #c[1], c[2] }
            end
            text = text .. c[1]
        end
        self.lines[#self.lines + 1] = text
        return row
    end

    -- Horizontal separator; its width is filled in once the card width is known.
    function b:rule()
        self.rules[#self.rules + 1] = self:add({ { "" } })
    end

    return b
end

local function one_line(s)
    return (s or ""):gsub("%s*\n%s*", " ")
end

local function render_diagnostic(b, d)
    local s = SEVERITY[d.severity] or SEVERITY[sev.ERROR]
    local header = { { M.icon(d.severity) .. " " .. s.label, s.hl } }
    local origin = M.origin(d)
    if origin then
        header[#header + 1] = { "  " .. origin, "Special" }
    end
    header[#header + 1] = { string.format("  Ln %d, Col %d", d.lnum + 1, d.col + 1), "Comment" }
    b:add(header)

    for _, l in ipairs(vim.split(vim.trim(d.message), "\n", { plain = true })) do
        b:add({ { "  " .. l } })
    end

    local lsp = d.user_data and d.user_data.lsp or {}

    local related = lsp.relatedInformation
    if type(related) == "table" and #related > 0 then
        b:add({ { "" } })
        b:add({ { "  Related", "Title" } })
        for _, r in ipairs(related) do
            local loc = r.location
            local path = vim.fn.fnamemodify(vim.uri_to_fname(loc.uri), ":~:.")
            local pos = string.format("%s:%d:%d", path, loc.range.start.line + 1, loc.range.start.character + 1)
            b:add({ { "    " .. pos, "Directory" }, { "  " .. one_line(r.message), "Comment" } })
        end
    end

    local href = lsp.codeDescription and lsp.codeDescription.href
    if href then
        b:add({ { "" } })
        b:add({ { "  Docs  ", "Title" }, { href, "Underlined" } })
    end
end

-- Ask every attached server for code actions on this line and report the count
-- in the card's footer.
local function request_fix_count(bufnr, lnum, diags, fbuf, fwin, row)
    local lsp_diags = {}
    for _, d in ipairs(diags) do
        if d.user_data and d.user_data.lsp then
            lsp_diags[#lsp_diags + 1] = d.user_data.lsp
        end
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, lnum, lnum + 1, false)[1] or ""

    vim.lsp.buf_request_all(bufnr, "textDocument/codeAction", function(client)
        return {
            textDocument = vim.lsp.util.make_text_document_params(bufnr),
            range = {
                start = { line = lnum, character = 0 },
                ["end"] = { line = lnum, character = vim.str_utfindex(line, client.offset_encoding) },
            },
            context = { diagnostics = lsp_diags, triggerKind = 1 },
        }
    end, function(results)
        vim.schedule(function()
            if not (vim.api.nvim_win_is_valid(fwin) and vim.api.nvim_buf_is_valid(fbuf)) then
                return
            end
            local n = 0
            for _, res in pairs(results) do
                if type(res.result) == "table" then
                    n = n + #res.result
                end
            end
            local chunks = n > 0
                and {
                    { FIX_ICON .. " " .. n .. (n == 1 and " fix" or " fixes") .. " available", "DiagnosticOk" },
                    { "  press <leader>ca",                                                    "Comment" },
                }
                or { { FIX_ICON .. " No automatic fixes", "Comment" } }

            local text = ""
            for _, c in ipairs(chunks) do
                text = text .. c[1]
            end
            vim.bo[fbuf].modifiable = true
            vim.api.nvim_buf_set_lines(fbuf, row, row + 1, false, { text })
            vim.bo[fbuf].modifiable = false
            local col = 0
            for _, c in ipairs(chunks) do
                vim.api.nvim_buf_set_extmark(fbuf, ns, row, col, { end_col = col + #c[1], hl_group = c[2] })
                col = col + #c[1]
            end
        end)
    end)
end

-- Show a card for `diags` (all on one line of one buffer). With `opts.show_file`
-- the file path goes in the title — used from the Problems panel, where the
-- card isn't next to the code it describes.
function M.show(diags, opts)
    opts = opts or {}
    local bufnr, lnum = diags[1].bufnr, diags[1].lnum

    local b = new_builder()
    for i, d in ipairs(diags) do
        if i > 1 then
            b:rule()
        end
        render_diagnostic(b, d)
    end

    -- Files only "virtually" opened by workspace-diagnostics have no attached
    -- client, so there is nobody to ask for fixes.
    local fix_row
    if
        vim.api.nvim_buf_is_loaded(bufnr)
        and #vim.lsp.get_clients({ bufnr = bufnr, method = "textDocument/codeAction" }) > 0
    then
        b:rule()
        fix_row = b:add({ { FIX_ICON .. " Looking for fixes…", "Comment" } })
    end

    local width = MIN_WIDTH
    for _, l in ipairs(b.lines) do
        width = math.max(width, vim.fn.strdisplaywidth(l))
    end
    width = math.min(width, MAX_WIDTH)
    for _, row in ipairs(b.rules) do
        local rule = string.rep("─", width)
        b.lines[row + 1] = rule
        b.hls[#b.hls + 1] = { row, 0, #rule, "FloatBorder" }
    end

    local counts = {}
    for _, d in ipairs(diags) do
        local label = SEVERITY[d.severity].label:lower()
        counts[label] = (counts[label] or 0) + 1
    end
    local summary = {}
    for _, s in ipairs({ sev.ERROR, sev.WARN, sev.INFO, sev.HINT }) do
        local label = SEVERITY[s].label:lower()
        local n = counts[label]
        if n then
            summary[#summary + 1] = n .. " " .. label .. (n > 1 and "s" or "")
        end
    end
    local title = table.concat(summary, ", ")
    if opts.show_file then
        title = title .. " · " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":~:.") .. ":" .. (lnum + 1)
    end

    local fbuf, fwin = vim.lsp.util.open_floating_preview(b.lines, "", {
        border = require("ui").border,
        focus_id = "diagnostic_card",
        width = width,
        max_width = MAX_WIDTH,
        max_height = 30,
        title = { { " " .. title .. " ", SEVERITY[diags[1].severity].hl } },
        title_pos = "left",
        close_events = { "CursorMoved", "InsertEnter", "BufLeave" },
    })

    -- A second press focuses the already-open card; nothing left to render.
    if fwin == vim.api.nvim_get_current_win() then
        return
    end

    vim.wo[fwin].wrap = true
    vim.wo[fwin].linebreak = true
    vim.api.nvim_buf_clear_namespace(fbuf, ns, 0, -1)
    for _, h in ipairs(b.hls) do
        vim.api.nvim_buf_set_extmark(fbuf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
    end

    if fix_row then
        request_fix_count(bufnr, lnum, diags, fbuf, fwin, fix_row)
    end
end

-- Card for the problems on the cursor line.
function M.open()
    local diags = line_diagnostics(vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0)[1] - 1)
    if #diags == 0 then
        vim.notify("No diagnostics on this line", vim.log.levels.INFO)
        return
    end
    M.show(diags)
end

-- "path:line:col: Error [source · code]: message", handy for pasting into a
-- search engine, an issue, or a chat.
function M.line(d)
    local path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(d.bufnr), ":~:.")
    local origin = M.origin(d)
    return string.format(
        "%s:%d:%d: %s%s: %s",
        path,
        d.lnum + 1,
        d.col + 1,
        SEVERITY[d.severity].label,
        origin and (" [" .. origin .. "]") or "",
        d.message
    )
end

-- Copy the cursor line's diagnostics, one M.line() each.
function M.copy()
    local bufnr = vim.api.nvim_get_current_buf()
    local lnum = vim.api.nvim_win_get_cursor(0)[1] - 1
    local diags = line_diagnostics(bufnr, lnum)
    if #diags == 0 then
        vim.notify("No diagnostics on this line", vim.log.levels.INFO)
        return
    end

    local out = vim.tbl_map(M.line, diags)
    vim.fn.setreg("+", table.concat(out, "\n"))
    vim.notify(string.format("Copied %d diagnostic%s", #diags, #diags > 1 and "s" or ""), vim.log.levels.INFO)
end

return M
