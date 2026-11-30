-- Project-wide diagnostics, like VS Code's Problems panel.
--
-- Most language servers only publish diagnostics for documents the editor has
-- opened. To get errors for the whole project we "virtually" open every project
-- file a client handles: send textDocument/didOpen with the file's contents,
-- without creating a loaded Neovim buffer. Diagnostics then arrive through the
-- normal publishDiagnostics handler, land in vim.diagnostic.get(), and show up
-- in Trouble like any other diagnostic.
--
-- Nothing runs until enable() is called (the Problems panel does that), so
-- startup cost is zero.

local M = {}

local MAX_FILES = 2000          -- per client, guards against huge repos
local MAX_FILE_SIZE = 512 * 1024
local BATCH_SIZE = 20           -- didOpen notifications per tick
local BATCH_DELAY = 30          -- ms between batches, keeps the UI responsive

-- Servers that already report project-wide diagnostics themselves.
-- rust-analyzer runs clippy over the whole workspace on save, and it re-runs
-- its native diagnostics for every open document after each edit, so
-- virtually opening the project would turn every keystroke into a
-- whole-project pass. gopls diagnoses every workspace package on its own;
-- extra open documents only add overlays it has to track.
local SKIP = { rust_analyzer = true, gopls = true }

local enabled = false
-- client_id -> true once that client has been indexed
local indexed = {}
-- client_id -> { [absolute path] = true } documents we opened on its behalf
local opened = {}
-- client_id -> { done, total } while that client's files are being sent
local progress = {}

local function list_files(root, cb)
	-- git respects .gitignore (skips node_modules, build output); rg is the
	-- fallback outside a repo and also honours ignore files.
	local cmds = {}
	if vim.fn.executable("git") == 1 then
		cmds[#cmds + 1] = { "git", "ls-files", "--cached", "--others", "--exclude-standard" }
	end
	if vim.fn.executable("rg") == 1 then
		cmds[#cmds + 1] = { "rg", "--files" }
	end

	local function try(i)
		if not cmds[i] then return cb({}) end
		vim.system(cmds[i], { cwd = root, text = true }, function(res)
			vim.schedule(function()
				if res.code ~= 0 then return try(i + 1) end
				cb(vim.split(res.stdout or "", "\n", { trimempty = true }))
			end)
		end)
	end
	try(1)
end

local function read_file(path)
	local stat = vim.uv.fs_stat(path)
	if not stat or stat.type ~= "file" or stat.size > MAX_FILE_SIZE then return nil end
	local f = io.open(path, "rb")
	if not f then return nil end
	local text = f:read("*a")
	f:close()
	-- Skip binaries that happen to match a filetype.
	if text:find("\0", 1, true) then return nil end
	return text
end

local function is_attached(path, client)
	local bufnr = vim.fn.bufnr(path)
	return bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr)
		and vim.lsp.buf_is_attached(bufnr, client.id)
end

local function index_client(client)
	if indexed[client.id] or SKIP[client.name] then return end
	local filetypes = client.config.filetypes
	-- Clients without filetypes (AI completion servers, etc.) aren't linters.
	if not filetypes or #filetypes == 0 or not client.root_dir then return end
	if not client:supports_method("textDocument/didOpen") then return end
	indexed[client.id] = true
	progress[client.id] = { done = 0, total = 0 }

	local wanted = {}
	for _, ft in ipairs(filetypes) do wanted[ft] = true end
	local root = client.root_dir

	list_files(root, function(files)
		local queue = {}
		for _, rel in ipairs(files) do
			local ft = vim.filetype.match({ filename = rel })
			if ft and wanted[ft] then
				queue[#queue + 1] = { path = vim.fs.normalize(root .. "/" .. rel), ft = ft }
				if #queue >= MAX_FILES then break end
			end
		end

		opened[client.id] = opened[client.id] or {}
		local set = opened[client.id]
		local p = progress[client.id] or {}
		p.total = #queue
		local i = 1
		local function step()
			if client:is_stopped() or i > #queue then
				-- A rescan may have started a newer run for this client.
				if progress[client.id] == p then progress[client.id] = nil end
				return vim.cmd("redrawstatus!")
			end
			p.done = i - 1
			vim.cmd("redrawstatus!")
			for _ = 1, BATCH_SIZE do
				local item = queue[i]
				if not item then break end
				i = i + 1
				if not set[item.path] and not is_attached(item.path, client) then
					local text = read_file(item.path)
					if text then
						local ok, lang = pcall(client.get_language_id, 0, item.ft)
						client:notify("textDocument/didOpen", {
							textDocument = {
								uri = vim.uri_from_fname(item.path),
								languageId = ok and lang or item.ft,
								version = 0,
								text = text,
							},
						})
						set[item.path] = true
					end
				end
			end
			vim.defer_fn(step, BATCH_DELAY)
		end
		step()
	end)
end

-- { done, total } files sent to the servers still being indexed, nil when
-- indexing is finished. Shown in the Problems panel's winbar.
function M.progress()
	local done, total, any = 0, 0, false
	for _, p in pairs(progress) do
		done, total, any = done + p.done, total + p.total, true
	end
	return any and { done = done, total = total } or nil
end

-- When the user really opens a file we virtually opened, close our copy first
-- so the server doesn't receive a duplicate didOpen for the same document.
local function release(path)
	for id, set in pairs(opened) do
		if set[path] then
			set[path] = nil
			local client = vim.lsp.get_client_by_id(id)
			if client and not client:is_stopped() then
				client:notify("textDocument/didClose", {
					textDocument = { uri = vim.uri_from_fname(path) },
				})
			end
		end
	end
end

function M.enable()
	if not enabled then
		enabled = true
		local group = vim.api.nvim_create_augroup("workspace_diagnostics", { clear = true })
		vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
			group = group,
			callback = function(ev)
				release(vim.fs.normalize(vim.fn.fnamemodify(ev.match, ":p")))
			end,
		})
		vim.api.nvim_create_autocmd("LspAttach", {
			group = group,
			callback = function(ev)
				local client = vim.lsp.get_client_by_id(ev.data.client_id)
				if client then index_client(client) end
			end,
		})
		vim.api.nvim_create_autocmd("LspDetach", {
			group = group,
			callback = function(ev)
				local client = vim.lsp.get_client_by_id(ev.data.client_id)
				if client and client:is_stopped() then
					indexed[client.id], opened[client.id], progress[client.id] = nil, nil, nil
				end
			end,
		})
	end
	for _, client in ipairs(vim.lsp.get_clients()) do
		index_client(client)
	end
end

-- Re-read every virtually opened file (picks up new files and edits made
-- outside Neovim, e.g. after a git checkout).
function M.rescan()
	for id, set in pairs(opened) do
		for path in pairs(set) do
			release(path)
		end
		indexed[id] = nil
	end
	enabled = false
	M.enable()
end

return M
