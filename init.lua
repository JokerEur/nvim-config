-- Desktop launches may skip shell startup files that set up user tools.
local user_home = vim.uv.os_homedir()
local executable_paths = vim.split(vim.env.PATH or "", ":", { plain = true, trimempty = true })
for _, relative_path in ipairs({ "/.local/bin", "/.cargo/bin" }) do
  local path = user_home .. relative_path
  if vim.uv.fs_stat(path) and not vim.tbl_contains(executable_paths, path) then
    table.insert(executable_paths, 1, path)
  end
end
vim.env.PATH = table.concat(executable_paths, ":")

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
	vim.fn.system({
		"git",
		"clone",
		"--filter=blob:none",
		"https://github.com/folke/lazy.nvim.git",
		"--branch=stable", -- latest stable release
		lazypath,
	})
end
vim.opt.rtp:prepend(lazypath)
vim.loader.enable()

-- Shim deprecated vim.lsp.buf_get_clients() to avoid noisy warnings from plugins
if vim.lsp and not vim.lsp._buf_get_clients_shim_applied then
  vim.lsp._buf_get_clients_shim_applied = true
  if vim.lsp.get_clients and vim.lsp.buf_get_clients then
    vim.lsp.buf_get_clients = function(bufnr)
      local clients = vim.lsp.get_clients({ bufnr = bufnr })
      local map = {}
      for _, client in ipairs(clients) do
        map[client.id] = client
      end
      return map
    end
  end
end

vim.lsp.log.set_level("ERROR")

require("nvim-options")
require("ui").setup()
require("git-info").setup()
require("mru").setup()
require("lazy").setup({
	{ import = "plugins" },
	{ import = "colorschemes" },
}, {
	ui = { border = require("ui").border },
})

-- Apply the user's persisted colorscheme (see lua/colorscheme.lua).
-- Colorscheme plugins in lua/colorschemes/ are loaded at startup (priority
-- 1000) and only register their schemes; the active one is chosen here.
require("colorscheme").apply()
