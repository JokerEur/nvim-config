-- The repository state the bars show, per root folder, asked from `git`
-- in the background:
--
--   branch, ahead/behind its upstream, and the working tree's files by kind
--   (staged/unstaged, added, modified, deleted, untracked, conflicts).
--
-- M.get(root) returns what is known so far and starts a refresh the first
-- time; the bars redraw when the answer lands. Refreshed on save, focus and
-- :cd.

local M = {}

local repos = {} -- root -> info

local function git(cwd, args, cb)
  local ok = pcall(vim.system, vim.list_extend({ "git", "-C", cwd, "--no-optional-locks" }, args),
    { text = true }, function(res)
      vim.schedule(function() cb(res.code == 0 and res.stdout or nil) end)
    end)
  if not ok then cb(nil) end
end

local function parse_status(out, r)
  local counts = { added = 0, modified = 0, deleted = 0, untracked = 0, conflicts = 0, staged = 0, changed = 0 }
  for line in out:gmatch("[^\n]+") do
    if line:sub(1, 2) == "##" then
      local ahead, behind = line:match("ahead (%d+)"), line:match("behind (%d+)")
      r.upstream = line:find("%.%.%.") ~= nil
      r.ahead, r.behind = tonumber(ahead) or 0, tonumber(behind) or 0
      r.branch = line:match("^## No commits yet on (%S+)") or line:match("^## (.-)%.%.%.")
        or line:match("^## (%S+)") or "detached"
      if line:find("^## HEAD %(no branch%)") then r.branch = "detached" end
    else
      local x, y = line:sub(1, 1), line:sub(2, 2)
      counts.changed = counts.changed + 1
      if x == "?" then
        counts.untracked = counts.untracked + 1
      elseif x == "U" or y == "U" or (x == y and (x == "A" or x == "D")) then
        counts.conflicts = counts.conflicts + 1
      else
        if x ~= " " then counts.staged = counts.staged + 1 end
        if x == "D" or y == "D" then
          counts.deleted = counts.deleted + 1
        elseif x == "A" then
          counts.added = counts.added + 1
        else
          counts.modified = counts.modified + 1
        end
      end
    end
  end
  r.files = counts
end

local function refresh(root)
  local r = repos[root] or {}
  repos[root] = r
  if r.busy then return end
  r.busy = true
  git(root, { "status", "--porcelain=v1", "--branch" }, function(out)
    r.busy = false
    r.repo = out ~= nil
    if out then parse_status(out, r) end
    vim.cmd.redrawstatus({ bang = true })
    -- barbar renders its tabline ahead of time; it listens for this.
    vim.api.nvim_exec_autocmds("User", { pattern = "GitInfoChanged", modeline = false })
  end)
end

-- What is known about the repository at `root` (default: cwd):
--   { repo, branch, upstream, ahead, behind, files = { added, modified, … } }
-- `repo` stays nil until git answered, false outside a repository.
function M.get(root)
  root = root or vim.uv.cwd()
  if not repos[root] then refresh(root) end
  return repos[root]
end

function M.refresh()
  for root in pairs(repos) do refresh(root) end
end

function M.setup()
  vim.api.nvim_create_autocmd({ "BufWritePost", "FocusGained", "DirChanged" }, {
    group = vim.api.nvim_create_augroup("GitInfo", { clear = true }),
    callback = M.refresh,
  })
  -- Commits, stages and pushes made from inside nvim.
  vim.api.nvim_create_autocmd("User", {
    group = "GitInfo",
    pattern = { "FugitiveChanged", "GitSignsUpdate", "NeogitStatusRefreshed" },
    callback = function()
      if M._pending then return end
      M._pending = true
      vim.defer_fn(function()
        M._pending = false
        M.refresh()
      end, 300)
    end,
  })
end

return M
