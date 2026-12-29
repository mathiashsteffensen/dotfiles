-- nvim --clean --headless -l tests/theme_sync.lua
vim.env.XDG_CONFIG_HOME = vim.fn.tempname()
vim.opt.rtp:prepend(vim.fn.getcwd() .. "/config/nvim")

local dir = vim.env.XDG_CONFIG_HOME .. "/mathiashsteffensen/tui"
vim.fn.mkdir(dir, "p")
vim.fn.writefile({ "jade" }, dir .. "/theme")
vim.cmd.colorscheme("julia")

local theme = require("julia_theme")
assert(theme.current() == "jade", "did not load the saved theme")

vim.fn.writefile({ "cobalt" }, dir .. "/new")
assert(vim.uv.fs_rename(dir .. "/new", dir .. "/theme"))
assert(vim.wait(2000, function()
  return theme.current() == "cobalt"
end), "did not reload the saved theme")
