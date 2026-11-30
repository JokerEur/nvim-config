-- The statusline as one flat line on the panels' surface (lua/ui.lua `line`),
-- in the colors of the active scheme:
--
--    NORMAL  ·  󰢱 lua/ui.lua ●  ·   master +4 ~2 −1  ·   2  1
--               lua_ls   stylua   luacheck  ·   lua ␣2  ·  12:5 42%
--
-- * like the lines of the `K` card: no filled blocks or stripes, segments
--   are parted by a faint " · ", the mode is its name in the mode's color
--   (the position takes the same color), so the bar changes with the mode
--   without breaking up
-- * left: what you are editing (file, branch, problems)
-- * right: what is working on it — language servers (a spinner and what
--   they are doing while busy, ✗ when one crashed), the formatter `<leader>lf`
--   uses, linters, Copilot, the debugger — then the file type and position
-- * a recording macro, search matches and the selection size light up in
--   their own colors at the start of the right side
-- * encoding / line endings show up only when they are not utf-8 / unix
-- * in the tree and the Problems panel the bar names the panel and lists the
--   keys worth knowing, like the cards' footers
local ui = require("ui")

local MODES = {
	n = "NORMAL", no = "O-PENDING", i = "INSERT", ic = "INSERT", ix = "INSERT",
	v = "VISUAL", V = "V-LINE", ["\22"] = "V-BLOCK",
	s = "SELECT", S = "S-LINE", ["\19"] = "S-BLOCK",
	R = "REPLACE", Rv = "V-REPLACE", c = "COMMAND", cv = "COMMAND", ce = "COMMAND",
	r = "PROMPT", rm = "MORE", ["r?"] = "CONFIRM", ["!"] = "SHELL", t = "TERMINAL", nt = "NORMAL",
}

-- Mode (first letter of vim.fn.mode()) -> highlight group whose fg colors the bar.
local MODE_COLORS = {
	n = "FloatTitle", i = "String", v = "Statement", V = "Statement", ["\22"] = "Statement",
	s = "Statement", S = "Statement", ["\19"] = "Statement",
	R = "DiagnosticError", c = "DiagnosticWarn", r = "DiagnosticWarn", ["!"] = "DiagnosticWarn",
	t = "DiagnosticInfo",
}

local ICONS = {
	mode = "\u{e62b}", -- nf-custom-vim
	copilot = "\u{f4b8}", -- nf-oct-copilot
	readonly = "\u{f033e}", -- nf-md-lock
	search = ui.icons.search,
	tree = "\u{f0645}", -- nf-md-file_tree
	problems = "\u{f0a3b}", -- nf-md-list_status
	lsp = "\u{f085}", -- nf-fa-cogs
	formatter = "\u{f1fc}", -- nf-fa-paint_brush
	linter = "\u{f45e}", -- nf-oct-checklist
	treesitter = "\u{f1bb}", -- nf-fa-tree
	clean = "\u{f00c}", -- nf-fa-check
	crashed = "\u{f00d}", -- nf-fa-times
	macro = "\u{f044a}", -- nf-md-record_rec
	debug = "\u{eb91}", -- nf-cod-debug_alt
	breakpoint = "\u{f111}", -- nf-fa-circle
}

local SPINNER = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

-- Colors of the current scheme, set by build_config().
local bar

local function hex(x)
	if x:sub(1, 1) == "#" then return x end
	return ui.color(x, "fg") or ui.color("Normal", "fg") or "#dcd7ba"
end

local function esc(s)
	return (s:gsub("%%", "%%%%"))
end

local function seg(parts, extra)
	return vim.tbl_extend("force", { parts = parts }, extra or {})
end

local function mode_color()
	return hex(MODE_COLORS[vim.api.nvim_get_mode().mode:sub(1, 1)] or "FloatTitle")
end

---------------------------------------------------------------------------
-- Segments (each returns a segment, or nil to hide it)
---------------------------------------------------------------------------

local function mode()
	local m = vim.api.nvim_get_mode().mode
	return seg({ { mode_color(), ICONS.mode .. " " .. (MODES[m] or MODES[m:sub(1, 1)] or m), true } })
end

local function file_icon(name)
	local ok, icon, group = pcall(require("mini.icons").get, "file", name)
	if ok then return { group, icon .. " " } end
	return { "Normal", "" }
end

-- 󰢱 lua/plugins/lualine.lua ● 󰌾
local function file()
	local name = vim.fn.expand("%:t")
	if name == "" then return seg({ { "dim", "[Scratch]" } }) end
	local parts = { file_icon(name) }
	local dir = vim.fn.expand("%:~:.:h")
	if dir ~= "." and dir ~= "" and vim.o.columns > 110 then
		parts[#parts + 1] = { "dim", esc(dir) .. "/" }
	end
	parts[#parts + 1] = { "Normal", esc(name), true }
	if vim.bo.modified then parts[#parts + 1] = { "DiagnosticWarn", " ●" } end
	if vim.bo.readonly or not vim.bo.modifiable then
		parts[#parts + 1] = { "dim", " " .. ICONS.readonly }
	end
	return seg(parts)
end

--  master +4 ~2 −1
local function git()
	local head = vim.b.gitsigns_head
	if not head or head == "" then return nil end
	local parts = { { "Special", ui.git_icons.branch .. " " }, { "Normal", esc(head) } }
	local d = vim.b.gitsigns_status_dict or {}
	for _, part in ipairs({
		{ d.added, ui.git_icons.added, "GitSignsAdd" },
		{ d.changed, ui.git_icons.changed, "GitSignsChange" },
		{ d.removed, ui.git_icons.removed, "GitSignsDelete" },
	}) do
		if (part[1] or 0) > 0 then parts[#parts + 1] = { part[3], " " .. part[2] .. part[1] } end
	end
	return seg(parts)
end

local SEVERITY_HL = { "DiagnosticError", "DiagnosticWarn", "DiagnosticInfo", "DiagnosticHint" }

-- Clients attached to the buffer, without Copilot (it has its own icon) and
-- the in-process rename-fix helper (lua/rename-fix.lua).
local function clients(bufnr)
	return vim.tbl_filter(function(client)
		return client.name ~= "copilot" and client.name ~= "rename-fix"
	end, vim.lsp.get_clients({ bufnr = bufnr or 0 }))
end

-- Language servers, as opposed to tools that speak LSP only to format or lint
-- (stylua, efm …): they answer hover, completion or definitions.
local function is_server(client)
	local caps = client.server_capabilities or {}
	return caps.hoverProvider or caps.completionProvider ~= nil or caps.definitionProvider
end

--  2  1, or  when a server is attached and has nothing to say.
local function diagnostics()
	local counts = vim.diagnostic.count(0)
	local parts = {}
	for sev = 1, 4 do
		if (counts[sev] or 0) > 0 then
			if #parts > 0 then parts[#parts + 1] = { "Normal", " " } end
			parts[#parts + 1] = { SEVERITY_HL[sev], ui.diagnostic_icons[sev] .. " " .. counts[sev] }
		end
	end
	if #parts == 0 then
		if #clients() == 0 then return nil end
		return seg({ { "DiagnosticOk", ICONS.clean } })
	end
	return seg(parts)
end

local function macro()
	local reg = vim.fn.reg_recording()
	if reg == "" then return nil end
	return seg({ { "DiagnosticError", ICONS.macro .. " REC @" .. reg, true } })
end

local function search()
	if vim.v.hlsearch == 0 then return nil end
	local ok, count = pcall(vim.fn.searchcount, { recompute = true, maxcount = 999 })
	if not ok or count.total == 0 then return nil end
	local total = count.incomplete == 2 and (count.maxcount .. "+") or count.total
	return seg({ { "Special", ICONS.search .. " " }, { "Normal", count.current .. "/" .. total } })
end

-- "12 lines" / "34 chars" / "3×12" while selecting.
local function selection()
	local m = vim.fn.mode()
	if not m:find("^[vV\22]") then return nil end
	local from, to = vim.fn.line("v"), vim.fn.line(".")
	local lines = math.abs(to - from) + 1
	local label
	if m == "V" then
		label = lines .. " lines"
	elseif m == "\22" then
		label = lines .. "×" .. (math.abs(vim.fn.virtcol(".") - vim.fn.virtcol("v")) + 1)
	elseif lines > 1 then
		label = lines .. " lines"
	else
		label = math.abs(vim.fn.col(".") - vim.fn.col("v")) + 1 .. " chars"
	end
	return seg({ { "Statement", label, true } })
end

-- LSP progress per client id, fed by LspProgress (see the autocmd below).
local progress = {}

-- Diagnostic sources that are not language servers: nvim-lint's linters for
-- the filetype, and any other namespace with diagnostics in this buffer.
local function linters()
	local names, seen = {}, {}
	local function add(name)
		if not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	if package.loaded.lint then
		for _, name in ipairs(require("lint").linters_by_ft[vim.bo.filetype] or {}) do add(name) end
	end
	for id, ns in pairs(vim.diagnostic.get_namespaces()) do
		local name = ns.name or ""
		if not name:find("^n?vim%.") and #vim.diagnostic.get(0, { namespace = id }) > 0 then add(name) end
	end
	return names
end

-- The tools working on the buffer, one after the other:
--   lua_ls ⠋ Indexing 40%  ·   stylua  ·   luacheck  ·
local function tools()
	if vim.bo.buftype ~= "" then return nil end
	local all = clients()
	local wide = vim.o.columns >= 120
	local parts = {}
	local function sep()
		if #parts > 0 then parts[#parts + 1] = { "dim", "  " } end
	end

	local servers = vim.tbl_filter(is_server, all)
	if #servers == 0 and #all == 0 then
		parts[#parts + 1] = { "dim", ICONS.lsp .. " no LSP" }
	elseif #servers > 0 then
		parts[#parts + 1] = { "Special", ICONS.lsp }
		for _, client in ipairs(servers) do
			local busy = progress[client.id]
			if client:is_stopped() then
				parts[#parts + 1] = { "DiagnosticError", " " .. ICONS.crashed .. " " .. esc(client.name) }
			elseif busy then
				local frame = SPINNER[math.floor(vim.uv.hrtime() / 1e8) % #SPINNER + 1]
				parts[#parts + 1] = { "DiagnosticWarn", " " .. frame .. " " .. esc(client.name) }
				if wide and busy.title then parts[#parts + 1] = { "dim", " " .. esc(busy.title) } end
				if busy.percentage then parts[#parts + 1] = { "dim", " " .. busy.percentage .. "%%" } end
			else
				parts[#parts + 1] = { "Normal", " " .. esc(client.name) }
			end
		end
	end

	if wide then
		local formatters = {}
		for _, client in ipairs(all) do
			if client:supports_method("textDocument/formatting", 0) then formatters[#formatters + 1] = client.name end
		end
		if #formatters > 0 then
			sep()
			parts[#parts + 1] = { "Special", ICONS.formatter .. " " }
			parts[#parts + 1] = { "Normal", esc(table.concat(formatters, ", ")) }
		elseif #all > 0 then
			sep()
			parts[#parts + 1] = { "dim", ICONS.formatter .. " none" }
		end

		local lint = linters()
		if #lint > 0 then
			sep()
			parts[#parts + 1] = { "Special", ICONS.linter .. " " }
			parts[#parts + 1] = { "Normal", esc(table.concat(lint, ", ")) }
		end
	end

	-- Copilot: dim when idle, accent while it is thinking, warning on trouble.
	if #vim.lsp.get_clients({ bufnr = 0, name = "copilot" }) > 0 then
		sep()
		local color = vim.g.copilot_pending and "FloatTitle"
			or vim.g.copilot_status == "Warning" and "DiagnosticWarn" or "dim"
		parts[#parts + 1] = { color, ICONS.copilot }
	end
	return seg(parts)
end

-- The debugger: the session and where it stands, or the breakpoints set in
-- this buffer while none runs. Only once nvim-dap has been loaded.
local function dap()
	if not package.loaded.dap then return nil end
	local d = require("dap")
	local session = d.session()
	if session then
		local name = session.config and session.config.name or "debug"
		local status = d.status()
		local color = session.stopped_thread_id and "DiagnosticWarn" or "DiagnosticError"
		local parts = { { color, ICONS.debug .. " " }, { color, esc(name), true } }
		if status ~= "" and vim.o.columns >= 120 then parts[#parts + 1] = { "dim", " · " .. esc(status) } end
		return seg(parts)
	end
	local ok, breakpoints = pcall(require("dap.breakpoints").get, vim.api.nvim_get_current_buf())
	local n = ok and #(breakpoints[vim.api.nvim_get_current_buf()] or {}) or 0
	if n == 0 then return nil end
	return seg({ { "DiagnosticError", ICONS.breakpoint .. " " }, { "Normal", tostring(n) } })
end

--  lua ␣2 · CRLF — the filetype (tree icon when treesitter highlights it),
-- the indent and, only when unusual, the encoding and line endings.
local function filetype()
	local ft = vim.bo.filetype
	if ft == "" or vim.bo.buftype ~= "" then return nil end
	local parts = {}
	if vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] then
		parts[#parts + 1] = { "String", ICONS.treesitter .. " " }
	end
	parts[#parts + 1] = { "Normal", ft }
	local width = vim.bo.shiftwidth > 0 and vim.bo.shiftwidth or vim.bo.tabstop
	parts[#parts + 1] = { "dim", (vim.bo.expandtab and " ␣" or " ⇥") .. width }
	local enc = vim.bo.fileencoding ~= "" and vim.bo.fileencoding or vim.o.encoding
	local unusual = {}
	if enc ~= "utf-8" then unusual[#unusual + 1] = enc:upper() end
	if vim.bo.fileformat ~= "unix" then unusual[#unusual + 1] = vim.bo.fileformat:upper() end
	if vim.bo.bomb then unusual[#unusual + 1] = "BOM" end
	if #unusual > 0 then parts[#parts + 1] = { "DiagnosticWarn", " · " .. table.concat(unusual, " · ") } end
	return seg(parts)
end

-- 12:5 42%
local function position()
	return seg({ { mode_color(), "%l:%v", true }, { "dim", " %p%%" } })
end

---------------------------------------------------------------------------
-- The two sides
---------------------------------------------------------------------------

-- The segments that are shown, in order, from a list with holes for the
-- hidden ones (n is the list's length).
local function shown(list, n)
	local out = {}
	for i = 1, n do
		if list[i] then out[#out + 1] = list[i] end
	end
	return out
end

-- The bars start one cell in, like the text in a card.
local function lead()
	return ui.hl(hex("Normal"), bar) .. " "
end

local function left()
	return lead() .. ui.line(shown({ mode(), file(), git(), diagnostics() }, 4), bar)
end

local function right()
	return (ui.line(shown({ macro(), search(), selection(), tools(), dap(), filetype(), position() }, 7), bar))
end

-- A panel's bar: its name and what it shows, then its keys.
local function panel(icon, name, info, hints)
	return {
		sections = {
			lualine_c = {
				{
					function()
						local extra = info()
						local accent = hex("FloatTitle")
						return lead() .. ui.line(shown({
							seg({ { accent, icon .. " " .. name, true } }),
							extra ~= "" and seg({ { "dim", extra } }) or nil,
						}, 2), bar)
					end,
					padding = { left = 0, right = 0 },
				},
			},
			lualine_x = {
				{
					function() return (ui.line({ seg({ { "dim", hints } }) }, bar)) end,
					padding = { left = 0, right = 1 },
				},
			},
		},
		filetypes = {},
	}
end

---------------------------------------------------------------------------

local function build_config()
	bar = ui.card_bg() or "#1f1f28"
	local text = ui.color("Normal", "fg") or "#dcd7ba"

	-- Between the two sides: just the bar.
	vim.opt.fillchars:append({ stl = " ", stlnc = " " })
	local section = { a = { fg = text, bg = bar }, b = { fg = text, bg = bar }, c = { fg = text, bg = bar } }
	local theme = {}
	for _, m in ipairs({ "normal", "insert", "visual", "replace", "command", "terminal", "inactive" }) do
		theme[m] = section
	end

	local tree = panel(ICONS.tree, "Explorer", function()
		return esc(vim.fn.fnamemodify(vim.uv.cwd() or "", ":~"))
	end, "⏎ open · K info · a add · r rename · d delete · ? keys")
	tree.filetypes = { "neo-tree" }

	local problems = panel(ICONS.problems, "Problems", function()
		local m = vim.w.trouble and vim.w.trouble.mode or ""
		return m ~= "problems" and esc(m) or ""
	end, "⏎ jump · K details · a fix · s scope · ? keys")
	problems.filetypes = { "trouble" }

	return {
		options = {
			theme = theme,
			globalstatus = true,
			component_separators = { left = "", right = "" },
			section_separators = { left = "", right = "" },
			disabled_filetypes = { statusline = { "dashboard", "alpha" } },
		},
		sections = {
			lualine_a = {},
			lualine_b = {},
			lualine_c = { { left, padding = { left = 0, right = 0 } } },
			lualine_x = { { right, padding = { left = 0, right = 1 } } },
			lualine_y = {},
			lualine_z = {},
		},
		inactive_sections = {
			lualine_c = {},
			lualine_x = {},
		},
		extensions = { tree, problems, "lazy" },
	}
end

return {
	"nvim-lualine/lualine.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	event = "VeryLazy",
	config = function()
		require("lualine").setup(build_config())

		local function refresh()
			require("lualine").refresh({ place = { "statusline" } })
		end

		local group = vim.api.nvim_create_augroup("lualine_card_style", { clear = true })
		-- With cmdheight=0 the bar is the only place a recording shows up.
		vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave", "LspAttach", "LspDetach" }, {
			group = group,
			callback = function() vim.schedule(refresh) end,
		})
		-- Track which servers are busy (indexing, loading the workspace …) and
		-- what with, so the tools segment can spin.
		vim.api.nvim_create_autocmd("LspProgress", {
			group = group,
			callback = function(args)
				local id = args.data.client_id
				local value = args.data.params and args.data.params.value or {}
				if value.kind == "end" then
					progress[id] = nil
				else
					local prev = progress[id] or {}
					progress[id] = { title = value.title or prev.title, percentage = value.percentage }
				end
				refresh()
			end,
		})
		vim.api.nvim_create_autocmd("LspDetach", {
			group = group,
			callback = function(args) progress[args.data.client_id] = nil end,
		})
		-- Re-derive the colors from the new scheme (after ui.lua's FloatTitle).
		vim.api.nvim_create_autocmd("ColorScheme", {
			group = group,
			callback = function()
				vim.schedule(function() require("lualine").setup(build_config()) end)
			end,
		})
	end,
}
