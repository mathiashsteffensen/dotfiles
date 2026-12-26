-- Keymaps are automatically loaded on the VeryLazy event.
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua

local function open_dashboard()
  Snacks.dashboard()
end

vim.keymap.set("n", "<leader>;", open_dashboard, { desc = "Dashboard" })
-- Kero/MyGo sends <S-;> for Shift+, on Danish macOS layouts under Kitty keyboard protocol.
vim.keymap.set("n", "<leader><S-;>", open_dashboard, { desc = "which_key_ignore" })
