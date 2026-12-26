return {
  {
    "cursortab/cursortab.nvim",
    version = "v0.8.1",
    build = "cd server && go build",
    keys = {
      { "<leader>ue", "<cmd>CursortabToggle<cr>", desc = "Toggle Autocomplete Edit Predictions" },
      {
        "<M-Tab>",
        function()
          if not require("cursortab").accept() then
            require("cursortab.daemon").send_event("trigger_completion")
          end
        end,
        mode = { "n", "i" },
        desc = "Accept or Request Autocomplete Edit",
      },
    },
    opts = {
      provider = {
        type = "zeta-2.1", -- Cursortab's prompt format, not the LM Studio model ID.
        url = "http://127.0.0.1:1234",
        model = "zeta-2.1@q4_k_m",
      },
      keymaps = {
        accept = false,
        partial_accept = false,
      },
      ui = {
        jump = { text = " ⌥Tab " },
      },
    },
  },
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      local frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
      local frame
      local timer

      local function refresh_statusline()
        require("lualine").refresh({ place = { "statusline" }, force = true })
      end

      table.insert(opts.sections.lualine_x, 1, function()
        return frame and frames[frame] .. " Autocompleting" or ""
      end)

      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("AutocompleteProgress", { clear = true }),
        pattern = "CursortabStateChanged",
        callback = function(event)
          local state = event.data.state
          if state == "PendingCompletion" or state == "StreamingCompletion" then
            if timer then
              return
            end
            frame = 1
            timer = vim.fn.timer_start(100, function()
              frame = frame % #frames + 1
              refresh_statusline()
            end, { ["repeat"] = -1 })
          elseif timer then
            vim.fn.timer_stop(timer)
            timer, frame = nil, nil
          else
            return
          end
          refresh_statusline()
        end,
      })
    end,
  },
}
