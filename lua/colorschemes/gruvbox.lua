return {
	"https://gitlab.com/motaz-shokry/gruvbox.nvim",
	name = "gruvbox",
	priority = 1000,
	config = function()
		-- LSP semantic-token overrides for "where does this type come from".
		-- Treesitter is purely syntactic — it can't tell `Arc` (std) from
		-- `ManifestRepository` (your own crate); both are just a capitalized
		-- identifier in type position, so they'd always share one `@type`
		-- color. rust-analyzer's semantic tokens carry that information as
		-- modifiers though: `library` = defined outside the current crate
		-- (stdlib *and* third-party deps), `defaultLibrary` = specifically
		-- Rust's actual std/core/alloc (the standard LSP modifier, so other
		-- servers' stdlibs get it too). Only `fg` on `.library` and only
		-- `bold` on `.defaultLibrary` (no `fg` there) so the two layer
		-- without one clobbering the other's color. Scoped to the
		-- struct/enum/interface/typeAlias/union token kinds so ordinary
		-- function/method calls from std or other crates keep their normal
		-- (green) function color instead of also turning aqua.
		local type_token_kinds = { "struct", "enum", "interface", "typeAlias", "union" }
		local lsp_type_origin_highlights = {}
		for _, kind in ipairs(type_token_kinds) do
			lsp_type_origin_highlights["@lsp.typemod." .. kind .. ".library"] = { fg = "aqua_lite" }
			lsp_type_origin_highlights["@lsp.typemod." .. kind .. ".defaultLibrary"] = { bold = true }
		end

		require("gruvbox").setup({
			variant = "hard",
			dark_variant = "medium",
			dim_inactive_windows = false,
			extend_background_behind_borders = false,

			enable = {
				terminal = true,
				migrations = true,
				devicons = true,
				lualine = true,
			},

			styles = {
				bold = true,
				italic = true,
				transparency = false,
			},

			-- This fork leaves `@operator` undefined, so it falls back to
			-- Neovim's dim built-in `Operator` group: `&`, `?`, `=`, etc.
			-- barely stand out from plain text. Link it to `@punctuation`
			-- (already styled orange) so operators are actually visible.
			highlight_groups = vim.tbl_extend("force", lsp_type_origin_highlights, {
				["@operator"] = { link = "@punctuation" },

				-- Upstream colors function parameters the same red as
				-- @keyword/@keyword.return/@keyword.conditional/etc, so
				-- argument names are indistinguishable from control-flow
				-- keywords at a glance. Their own legacy `@parameter` alias
				-- already uses blue_lite italic — align the modern capture
				-- with that instead of the colliding red.
				["@variable.parameter"] = { fg = "blue_lite", italic = true },

				-- `@keyword.modifier` (const/static/pub/readonly, ...) isn't
				-- styled at all, so it silently falls back to plain
				-- `@keyword` red. Upstream already defines `@storageclass`
				-- (blue_dark, bold) for this exact concept under the old
				-- query naming — wire the modern capture to it so modifiers
				-- read as a distinct family from if/return/for.
				["@keyword.modifier"] = { link = "@storageclass" },
			}),
		})

		-- The active colorscheme is applied centrally by lua/colorscheme.lua
		-- (which persists the user's choice), so we only register/compile here.
	end,
	init = function()
		vim.opt.background = "dark"
	end,
}
