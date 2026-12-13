-- Autocmds are automatically loaded on the VeryLazy event.
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua

local augroup = vim.api.nvim_create_augroup("dotfiles", { clear = true })

-- Match Zed's Shift-T shortcut for opening the Go or Ruby test file.
vim.api.nvim_create_autocmd("FileType", {
  group = augroup,
  pattern = { "go", "ruby" },
  callback = function(event)
    vim.keymap.set("n", "T", function()
      local path = vim.api.nvim_buf_get_name(0)
      local target
      if vim.bo.filetype == "go" then
        if path == "" or path:match("_test%.go$") then
          return
        end
        target = path:gsub("%.go$", "_test.go")
      else
        local root = vim.fs.root(0, { ".git", "Gemfile" }) or vim.fn.getcwd()
        local relative = vim.fs.relpath(root, path)
        if not relative or not (relative:match("^app/") or relative:match("^lib/")) then
          return
        end
        target = root .. "/specs/" .. relative:sub(5):gsub("%.rb$", "_test.rb")
      end
      vim.cmd.edit(vim.fn.fnameescape(target))
    end, { buffer = event.buf, desc = "Go to test file" })
  end,
})

-- Generic YAML formatters can damage Go templates. Leave Helm templates alone.
vim.api.nvim_create_autocmd("FileType", {
  group = augroup,
  pattern = "helm",
  callback = function()
    vim.b.autoformat = false
  end,
})
