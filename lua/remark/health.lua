local M = {}

local function one_of(name, value, allowed)
  if vim.tbl_contains(allowed, value) then
    vim.health.ok(string.format("%s = %s", name, vim.inspect(value)))
  else
    vim.health.error(
      string.format(
        "%s must be one of %s, got %s",
        name,
        table.concat(vim.tbl_map(vim.inspect, allowed), ", "),
        vim.inspect(value)
      )
    )
  end
end

local function check_gh()
  vim.health.start("remark: GitHub export (optional)")
  if vim.fn.executable("gh") == 0 then
    vim.health.warn("gh isn't installed, :RemarkExport github needs it", {
      "install it from https://cli.github.com",
    })
    return
  end
  vim.health.ok("gh is installed")
  -- checkhealth runs in a coroutine, so wait here instead of github.run's async path
  local ok, res = pcall(function()
    return vim.system({ "gh", "auth", "status" }, { text = true, timeout = 5000 }):wait()
  end)
  if not ok then
    vim.health.warn("couldn't run gh auth status: " .. tostring(res))
  elseif res.code ~= 0 then
    local out = vim.trim((res.stderr or "") .. "\n" .. (res.stdout or ""))
    vim.health.warn(
      "gh auth status failed: " .. (out ~= "" and out or ("exited w/ " .. res.code)),
      { "run gh auth login" }
    )
  else
    vim.health.ok("gh is logged in")
  end
end

function M.check()
  vim.health.start("remark")
  if vim.fn.has("nvim-0.12") == 1 then
    vim.health.ok("Neovim >= 0.12")
  else
    vim.health.error("remark.nvim needs Neovim >= 0.12")
  end

  if vim.fn.has("clipboard") == 1 then
    vim.health.ok("clipboard provider found")
  else
    vim.health.warn("no clipboard provider, :RemarkDone copies to the unnamed register instead", {
      "see :h clipboard",
    })
  end

  local options = require("remark.config").options
  one_of("open", options.open, { "vsplit", "split", "tab", "current" })
  one_of("github.mode", options.github.mode, { "copy", "run" })

  check_gh()

  vim.health.start("remark: OpenCode export (optional)")
  if vim.fn.executable("opencode") == 1 then
    vim.health.ok("opencode is installed")
  else
    vim.health.warn("opencode isn't installed, :RemarkExport opencode needs it", {
      "install it from https://opencode.ai",
    })
  end
end

return M
