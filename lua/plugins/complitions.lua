return {
  -- Enhanced snippet engine (optimized)
  {
    "L3MON4D3/LuaSnip",
    event = "InsertEnter",
    dependencies = { "rafamadriz/friendly-snippets" },
    config = function()
      require("luasnip").config.setup({
        history = true,
        updateevents = "TextChanged,TextChangedI",
        region_check_events = "InsertEnter",
        delete_check_events = "InsertLeave",
      })

      -- Load snippets efficiently
      require("luasnip.loaders.from_vscode").lazy_load()
      require("luasnip.loaders.from_vscode").lazy_load({ paths = {
        vim.fn.stdpath("config") .. "/snippets",
      }})
    end,
  },

  -- Main completion engine with optimized performance
  {
    "hrsh7th/nvim-cmp",
    event = "InsertEnter",
    dependencies = {
      "hrsh7th/cmp-nvim-lsp",
      "L3MON4D3/LuaSnip",
      "saadparwaiz1/cmp_luasnip",
      "hrsh7th/cmp-path",
      "hrsh7th/cmp-buffer",
      "onsails/lspkind.nvim",
    },
    config = function()
      local cmp = require("cmp")
      local card = require("completion-card")
      card.setup()
      local luasnip = require("luasnip")

      -- Clean border style
      local border_opts = {
        border = require("ui").border,
        winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:PmenuSel",
      }

      cmp.setup({
        snippet = {
          expand = function(args)
            luasnip.lsp_expand(args.body)
          end,
        },

        window = {
          completion = {
            border = border_opts.border,
            winhighlight = border_opts.winhighlight,
            scrollbar = false,
            col_offset = -3,
            side_padding = 0,
          },
          -- Same look as the `K` hover card (lua/completion-card.lua)
          documentation = card.window(),
        },

        -- Smart mappings - FIXED: Added C-n/C-p mappings
        mapping = cmp.mapping.preset.insert({
          ["<C-Space>"] = cmp.mapping.complete(),
          ["<C-e>"] = cmp.mapping.abort(),
          ["<CR>"] = cmp.mapping.confirm({
            select = true,
            behavior = cmp.ConfirmBehavior.Replace,
          }),
          -- Navigate the completion menu with C-j/C-k. When the menu is closed
          -- they fall back to their normal insert-mode mapping (C-k = signature help).
          ["<C-j>"] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_next_item({ behavior = cmp.SelectBehavior.Select })
            else
              fallback()
            end
          end, { "i", "s" }),
          ["<C-k>"] = cmp.mapping(function(fallback)
            if cmp.visible() then
              cmp.select_prev_item({ behavior = cmp.SelectBehavior.Select })
            else
              fallback()
            end
          end, { "i", "s" }),
          -- Scroll documentation without leaving insert mode
          ["<C-f>"] = cmp.mapping.scroll_docs(4),
          ["<C-b>"] = cmp.mapping.scroll_docs(-4),
          -- Tab: jump luasnip placeholders only (no completion navigation)
          ["<Tab>"] = cmp.mapping(function(fallback)
            if luasnip.expand_or_jumpable() then
              luasnip.expand_or_jump()
            else
              fallback()
            end
          end, { "i", "s" }),
          ["<S-Tab>"] = cmp.mapping(function(fallback)
            if luasnip.jumpable(-1) then
              luasnip.jump(-1)
            else
              fallback()
            end
          end, { "i", "s" }),
        }),

        -- Prioritized sources with limits
        sources = {
          { name = "nvim_lsp", priority = 1000, max_item_count = 12 },
          { name = "luasnip", priority = 750, max_item_count = 3 },
          { name = "path", priority = 500 },
          {
            name = "buffer",
            priority = 250,
            max_item_count = 5,
            -- Plain buffer words only after 3 chars, so they don't crowd the
            -- menu while the LSP is still answering.
            keyword_length = 3,
            option = {
              get_bufnrs = function()
                -- Only consider visible buffers
                local bufs = {}
                for _, win in ipairs(vim.api.nvim_list_wins()) do
                  bufs[vim.api.nvim_win_get_buf(win)] = true
                end
                return vim.tbl_keys(bufs)
              end
            }
          },
        },

        -- icon · label+signature · kind · module/type + source (lua/completion-card.lua)
        formatting = {
          fields = { "icon", "abbr", "kind", "menu" },
          expandable_indicator = true,
          format = card.format,
        },

        -- Performance optimizations
        performance = {
          -- Delay between a source answering and the menu redrawing.
          debounce = 20,
          throttle = 20,
          max_view_entries = 12,
          -- How long the menu waits for a slow LSP before showing what the
          -- other sources already have (LSP items merge in when they arrive).
          fetching_timeout = 200,
        },

        -- Completion behavior - IMPORTANT: Remove autocomplete triggers
        completion = {
          -- First item highlighted: <CR> accepts what you see (noinsert keeps
          -- the typed text until then).
          completeopt = "menu,menuone,noinsert",
          keyword_length = 2,
          -- Default includes InsertEnter + TextChanged; InsertEnter can feel like a freeze in big projects
          -- (especially with AI sources). Keep auto-complete while typing only.
          autocomplete = {
            cmp.TriggerEvent.TextChanged,
          },
        },

        experimental = {
          native_menu = false,
        },

        view = {
          entries = {
            name = "custom",
            selection_order = "near_cursor",
          },
        },

        -- Disable completion in huge or special buffers to keep things snappy
        enabled = function()
          local ok, stats = pcall(vim.uv.fs_stat, vim.api.nvim_buf_get_name(0))
          if ok and stats and stats.size and stats.size > 512 * 1024 then -- > 512KB
            return false
          end

          local ok_lines, line_count = pcall(vim.api.nvim_buf_line_count, 0)
          if ok_lines and line_count and line_count > 10000 then
            return false
          end

          if vim.bo.buftype == "prompt" then
            return false
          end

          return true
        end,
      })

      -- Filetype-specific settings
      cmp.setup.filetype("gitcommit", {
        sources = cmp.config.sources({
          { name = "buffer" },
        })
      })

      cmp.setup.filetype("markdown", {
        sources = cmp.config.sources({
          { name = "path" },
          { name = "buffer" },
        })
      })

      -- Global optimizations
      vim.o.completeopt = "menu,menuone,noselect,noinsert"
      vim.o.pumheight = 10
    end,
  },
}
