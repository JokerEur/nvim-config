-- LSP inlay hints (`: Type`, `arg:`, `-> Ret`) drawn inline like Neovim's
-- built-in ones, except on the line being typed on: there they sit at the end
-- of the line, so they stay visible but don't push the cursor around every
-- time the server re-sends them.
--
--   setup()        once; hooks the server's `workspace/inlayHint/refresh`
--   attach(bufnr)  from LspAttach for clients with textDocument/inlayHint
--   toggle()       show/hide everywhere, returns the new state
local M = {}

local METHOD = "textDocument/inlayHint"
local DEBOUNCE_MS = 250
local RETRY_MS = 1000

local ns = vim.api.nvim_create_namespace("inlay-hints")
local group = vim.api.nvim_create_augroup("inlay-hints", { clear = true })

local enabled = true
local bufs = {} -- bufnr -> { timer = uv_timer?, eol_row = integer? }

local function supported(bufnr)
  return #vim.lsp.get_clients({ bufnr = bufnr, method = METHOD }) > 0
end

-- 0-based row being typed on in `bufnr`, or nil when not typing there.
local function typing_row(bufnr, typing)
  if typing == nil then typing = vim.api.nvim_get_mode().mode:find("^[iR]") ~= nil end
  if not typing or bufnr ~= vim.api.nvim_get_current_buf() then return nil end
  return vim.api.nvim_win_get_cursor(0)[1] - 1
end

local function label(hint)
  if type(hint.label) == "string" then return hint.label end
  local parts = {}
  for _, part in ipairs(hint.label) do parts[#parts + 1] = part.value end
  return table.concat(parts)
end

-- Redraw the hints already on `row` inline or at end of line. Extmarks follow
-- edits, so their positions stay right while the line is being typed on.
local function place_row(bufnr, row, pos)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, { row, 0 }, { row, -1 }, { details = true })
  for _, m in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(bufnr, ns, m[2], m[3], {
      id = m[1],
      virt_text = m[4].virt_text,
      virt_text_pos = pos,
      strict = false,
    })
  end
end

-- Move the end-of-line row along with the cursor (nil `typing` = ask the mode).
local function sync_row(bufnr, typing)
  local st = bufs[bufnr]
  if not st then return end
  local row = typing_row(bufnr, typing)
  if row == st.eol_row then return end
  if st.eol_row then place_row(bufnr, st.eol_row, "inline") end
  if row then place_row(bufnr, row, "eol") end
  st.eol_row = row
end

local function render(bufnr, results)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local eol_row = typing_row(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)

  for client_id, res in pairs(results) do
    local client = vim.lsp.get_client_by_id(client_id)
    if client and not res.err and type(res.result) == "table" then
      for _, hint in ipairs(res.result) do
        local row = hint.position.line
        local line = lines[row + 1]
        if line then
          local col = vim.str_byteindex(line, client.offset_encoding, hint.position.character, false)
          local vt = {}
          if hint.paddingLeft then vt[#vt + 1] = { " " } end
          vt[#vt + 1] = { label(hint), "LspInlayHint" }
          if hint.paddingRight then vt[#vt + 1] = { " " } end
          vim.api.nvim_buf_set_extmark(bufnr, ns, row, col, {
            virt_text = vt,
            virt_text_pos = row == eol_row and "eol" or "inline",
            strict = false,
          })
        end
      end
    end
  end
  bufs[bufnr].eol_row = eol_row
end

local schedule

local function request(bufnr)
  if not enabled or not bufs[bufnr] or not vim.api.nvim_buf_is_valid(bufnr) then return end
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)

  vim.lsp.buf_request_all(bufnr, METHOD, function(client)
    local last = vim.api.nvim_buf_line_count(bufnr) - 1
    local text = vim.api.nvim_buf_get_lines(bufnr, last, last + 1, false)[1] or ""
    return {
      textDocument = vim.lsp.util.make_text_document_params(bufnr),
      range = {
        start = { line = 0, character = 0 },
        ["end"] = { line = last, character = vim.str_utfindex(text, client.offset_encoding) },
      },
    }
  end, function(results)
    -- Positions from an older version of the text would land in the wrong
    -- place; the edit that changed it has already queued a fresh request.
    if not enabled or not bufs[bufnr] or not vim.api.nvim_buf_is_valid(bufnr) then return end
    if vim.api.nvim_buf_get_changedtick(bufnr) ~= tick then return end
    -- Still indexing ("content modified" / "server cancelled"): ask again.
    for _, res in pairs(results) do
      if res.err and (res.err.code == -32801 or res.err.code == -32802) then
        return vim.defer_fn(function() schedule(bufnr) end, RETRY_MS)
      end
    end
    render(bufnr, results)
  end)
end

function schedule(bufnr)
  local st = bufs[bufnr]
  if not st then return end
  st.timer = st.timer or vim.uv.new_timer()
  st.timer:stop()
  st.timer:start(DEBOUNCE_MS, 0, vim.schedule_wrap(function() request(bufnr) end))
end

local function detach(bufnr)
  local st = bufs[bufnr]
  if not st then return end
  if st.timer then
    st.timer:stop()
    st.timer:close()
  end
  bufs[bufnr] = nil
  pcall(vim.api.nvim_clear_autocmds, { group = group, buffer = bufnr })
  if vim.api.nvim_buf_is_valid(bufnr) then vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1) end
end

function M.attach(bufnr)
  if bufs[bufnr] then return schedule(bufnr) end -- another client joined
  bufs[bufnr] = {}

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertLeave" }, {
    group = group,
    buffer = bufnr,
    callback = function() schedule(bufnr) end,
  })
  -- The mode hasn't switched yet when InsertEnter/InsertLeave fire.
  vim.api.nvim_create_autocmd("InsertEnter", {
    group = group,
    buffer = bufnr,
    callback = function() sync_row(bufnr, true) end,
  })
  vim.api.nvim_create_autocmd("InsertLeave", {
    group = group,
    buffer = bufnr,
    callback = function() sync_row(bufnr, false) end,
  })
  vim.api.nvim_create_autocmd("CursorMovedI", {
    group = group,
    buffer = bufnr,
    callback = function() sync_row(bufnr, true) end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    buffer = bufnr,
    callback = function() detach(bufnr) end,
  })

  request(bufnr)
end

function M.toggle()
  enabled = not enabled
  for bufnr in pairs(bufs) do
    if enabled then
      request(bufnr)
    elseif vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    end
  end
  return enabled
end

function M.setup()
  -- Servers ask for a refresh when their view changes (e.g. rust-analyzer
  -- finishing indexing); the built-in handler only refreshes its own hints.
  vim.lsp.handlers["workspace/inlayHint/refresh"] = function(err, _, ctx)
    local client = not err and vim.lsp.get_client_by_id(ctx.client_id)
    if client then
      for bufnr in pairs(client.attached_buffers) do
        schedule(bufnr)
      end
    end
    return vim.NIL
  end

  vim.api.nvim_create_autocmd("LspDetach", {
    group = group,
    callback = function(args)
      -- The detaching client is still listed until this returns.
      vim.schedule(function()
        if bufs[args.buf] and not supported(args.buf) then detach(args.buf) end
      end)
    end,
  })
end

return M
