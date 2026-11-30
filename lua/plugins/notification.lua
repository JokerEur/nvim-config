-- Notifications and LSP progress (fidget) as a card in the style of lua/ui.lua:
-- rounded border on the float background, the group name like a card title,
-- levels with the cards' diagnostic glyphs and colors.
--
--   ╭─────────────────────────────────────────╮
--   │                         󰂚 Notifications │
--   │                          Saved 3 files  │
--   │            (2×) Something failed badly  │
--   │                                   ───── │
--   │                               lua_ls ⠋ │
--   │           Loading workspace (40%) Diag… │
--   ╰─────────────────────────────────────────╯
--
-- Long messages wrap instead of being cut off, repeats are counted, and the
-- card keeps clear of the tree and the Problems panel.
local ui = require("ui")
local S = vim.diagnostic.severity

-- Messages are word-wrapped to this width (the card is 60 wide, minus the
-- level glyph and padding); fidget's own reflow splits words.
local WRAP = 52

local function wrap(text)
  local out = {}
  for _, para in ipairs(vim.split(text, "\n")) do
    local line = ""
    for word in para:gmatch("%S+") do
      if line ~= "" and vim.fn.strdisplaywidth(line .. " " .. word) > WRAP then
        out[#out + 1] = line
        line = word
      else
        line = line == "" and word or (line .. " " .. word)
      end
    end
    out[#out + 1] = line
  end
  return table.concat(out, "\n")
end

return {
	"j-hui/fidget.nvim",
	event = "VeryLazy",
	opts = {
		progress = {
			poll_rate = 0,
			suppress_on_insert = true,
			ignore_done_already = false,
			ignore_empty_message = true,
			ignore = { "null-ls", "none-ls" },
			display = {
				render_limit = 8,
				done_ttl = 3,
				done_icon = "✓",
				done_style = "DiagnosticOk",
				progress_ttl = math.huge,
				progress_icon = { pattern = "dots", period = 1 },
				progress_style = "Comment",
				group_style = "FloatTitle",
				icon_style = "FloatTitle",
				priority = 30,
				skip_history = false,
				format_message = function(msg)
					local message = msg.message or ""
					if msg.percentage ~= nil then
						local label = message ~= "" and message or "Working"
						return string.format("%s (%d%%)", label, msg.percentage)
					end
					if message ~= "" then
						return message
					end
					return msg.done and "Done" or "In progress…"
				end,
				format_annote = function(msg)
					return msg.title or ""
				end,
				format_group_name = function(group)
					return tostring(group)
				end,
			},
		},
		notification = {
			poll_rate = 10,
			filter = vim.log.levels.INFO,
			history_size = 128,
			override_vim_notify = true,
			configs = {
				default = {
					name = "Notifications",
					icon = "\u{f009a}", -- nf-md-bell
					icon_on_left = true,
					ttl = 5,
					group_style = "FloatTitle",
					icon_style = "FloatTitle",
					annote_style = "Comment",
					debug_style = "Comment",
					info_style = "DiagnosticInfo",
					warn_style = "DiagnosticWarn",
					error_style = "DiagnosticError",
					debug_annote = "\u{f188}", -- nf-fa-bug
					info_annote = ui.diagnostic_icons[S.INFO],
					warn_annote = ui.diagnostic_icons[S.WARN],
					error_annote = ui.diagnostic_icons[S.ERROR],
					update_hook = function(item)
						require("fidget.notification").set_content_key(item)
					end,
				},
			},
			view = {
				-- Group name on top, like a card title; newest at the bottom.
				stack_upwards = false,
				align = "message",
				reflow = "hard",
				icon_separator = " ",
				group_separator = "─────",
				group_separator_hl = "FloatBorder",
				line_margin = 1,
				render_message = function(msg, cnt)
					msg = wrap(msg)
					return cnt == 1 and msg or string.format("(%d×) %s", cnt, msg)
				end,
			},
			window = {
				normal_hl = "NormalFloat",
				border_hl = "FloatBorder",
				winblend = 0,
				border = ui.border,
				zindex = 45,
				max_width = 60,
				max_height = 15,
				x_padding = 1,
				y_padding = 1,
				-- Top-right corner, just under the tabline.
				align = "top",
				h_align = "right",
				relative = "editor",
				avoid = { "neo-tree", "trouble" },
			},
		},
		integration = {
			["nvim-tree"] = { enable = false },
		},
	},
}
