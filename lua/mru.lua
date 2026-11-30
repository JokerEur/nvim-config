-- Lightweight "most recently used file" tracker.
-- Used by Telescope's find_files picker to surface recently opened
-- files first when the prompt is empty (see lua/plugins/telescope.lua).
local M = {}

local data_file = vim.fn.stdpath("data") .. "/mru_files.json"
local data = nil

local function load()
	if data then
		return data
	end
	data = {}
	local f = io.open(data_file, "r")
	if f then
		local content = f:read("*a")
		f:close()
		local ok, decoded = pcall(vim.json.decode, content)
		if ok and type(decoded) == "table" then
			data = decoded
		end
	end
	return data
end

local function save()
	if not data then
		return
	end
	local f = io.open(data_file, "w")
	if f then
		f:write(vim.json.encode(data))
		f:close()
	end
end

function M.touch(path)
	if not path or path == "" then
		return
	end
	local d = load()
	d[path] = os.time()
end

-- Higher is more recent; 0 means "never tracked".
function M.score(path)
	load()
	return data[path] or 0
end

function M.setup()
	local group = vim.api.nvim_create_augroup("MruTracker", { clear = true })
	vim.api.nvim_create_autocmd("BufReadPost", {
		group = group,
		callback = function(args)
			if vim.bo[args.buf].buftype == "" then
				M.touch(vim.api.nvim_buf_get_name(args.buf))
			end
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = save,
	})
end

return M
