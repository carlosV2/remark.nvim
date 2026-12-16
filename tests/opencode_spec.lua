local h = require("tests.helpers")
local test, eq = h.test, h.eq

-- don't depend on opencode being installed wherever the tests run
local opencode_installed = true
local executable = vim.fn.executable
vim.fn.executable = function(name)
  if name == "opencode" then
    return opencode_installed and 1 or 0
  end
  return executable(name)
end

local sessions_json = vim.json.encode({
  { id = "ses_old", title = "Old", updated = 1000, created = 1000 },
  { id = "ses_new", title = "New", updated = 3000, created = 500 },
  { id = "ses_mid", title = "", updated = 2000, created = 2000 },
})

-- fakes opencode, answering each command w/ the result for its subcommand,
-- `run` is spawned w/o waiting so its result is just the spawn error, if any
local function fake(results)
  local calls = {}
  local opencode = require("remark.exporters.opencode")
  opencode.run = function(cmd, on_exit)
    table.insert(calls, cmd)
    on_exit(results[cmd[2]] or { code = 0, stdout = "", stderr = "" })
  end
  opencode.spawn = function(cmd)
    table.insert(calls, cmd)
    return results[cmd[2]]
  end
  return calls
end

local function one_comment()
  h.answer("a remark")
  h.edit("a.lua", { "1", "2" })
  h.cmd("2RemarkComment")
end

test("sort puts the most recently updated first", function()
  h.reset()
  local sorted = require("remark.exporters.opencode").sort(vim.json.decode(sessions_json))
  eq(
    vim.tbl_map(function(s)
      return s.id
    end, sorted),
    { "ses_new", "ses_mid", "ses_old" }
  )
end)

test("format_item shows the title, or the id w/o one, and how long ago", function()
  h.reset()
  local opencode = require("remark.exporters.opencode")
  eq(
    opencode.format_item({ id = "x", title = "Fix", updated = 100000 * 1000 }, 100030),
    "Fix  (just now)"
  )
  eq(opencode.format_item({ id = "x", title = "", updated = 0 }, 7200), "x  (2h ago)")
  eq(opencode.format_item({ id = "x", title = "Fix", updated = 0 }, 300), "Fix  (5m ago)")
  eq(opencode.format_item({ id = "x", title = "Fix", updated = 0 }, 86400 * 3), "Fix  (3d ago)")
end)

test("sends the text export to the picked session", function()
  h.reset()
  one_comment()
  local calls = fake({ session = { code = 0, stdout = sessions_json, stderr = "" } })
  h.pick(2)
  vim.cmd("RemarkExport opencode")
  eq(calls[1], { "opencode", "session", "list", "--format", "json" })
  eq(
    vim.tbl_map(function(s)
      return s.id
    end, h.last_select.items),
    { "ses_new", "ses_mid", "ses_old" }
  )
  local text =
    table.concat(require("remark.exporters.text").lines(require("remark.ui").review()), "\n")
  eq(calls[2], { "opencode", "run", "--session", "ses_mid", text })
  eq(h.notes[#h.notes].msg, "remark: sent the review to opencode session 'ses_mid'")
end)

test("cancelling the picker sends nothing", function()
  h.reset()
  one_comment()
  local calls = fake({ session = { code = 0, stdout = sessions_json, stderr = "" } })
  h.pick(99)
  vim.cmd("RemarkExport opencode")
  eq(#calls, 1)
end)

test("no sessions", function()
  h.reset()
  one_comment()
  fake({ session = { code = 0, stdout = "[]", stderr = "" } })
  vim.cmd("RemarkExport opencode")
  eq(h.notes[#h.notes].msg, "remark: no opencode sessions in this project")
  eq(h.notes[#h.notes].level, vim.log.levels.WARN)
end)

test("listing sessions fails", function()
  h.reset()
  one_comment()
  fake({ session = { code = 1, stdout = "", stderr = "boom" } })
  vim.cmd("RemarkExport opencode")
  eq(h.notes[#h.notes].msg, "remark: opencode export failed: boom")
  eq(h.notes[#h.notes].level, vim.log.levels.ERROR)
end)

test("run can't be started", function()
  h.reset()
  one_comment()
  fake({
    session = { code = 0, stdout = sessions_json, stderr = "" },
    run = "ENOENT: no such file or directory",
  })
  h.pick(1)
  vim.cmd("RemarkExport opencode")
  eq(
    h.notes[#h.notes].msg,
    "remark: couldn't send the review to opencode session 'New': ENOENT: no such file or directory"
  )
  eq(h.notes[#h.notes].level, vim.log.levels.ERROR)
end)

test("opencode not installed", function()
  h.reset()
  one_comment()
  opencode_installed = false
  vim.cmd("RemarkExport opencode")
  opencode_installed = true
  eq(
    h.notes[#h.notes].msg,
    "remark: opencode export failed: opencode isn't installed, see https://opencode.ai"
  )
end)

h.done()
