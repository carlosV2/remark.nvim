local M = {}

local function notify(msg, level)
  require("remark.ui").notify(msg, level)
end

-- swapped out in tests, on_exit gets vim.system's result on the main loop
function M.run(cmd, on_exit)
  local ok, err = pcall(vim.system, cmd, { text = true }, function(res)
    vim.schedule(function()
      on_exit(res)
    end)
  end)
  if not ok then
    vim.schedule(function()
      on_exit({ code = -1, stdout = "", stderr = tostring(err) })
    end)
  end
end

local function failure(res)
  local err = vim.trim(res.stderr or "")
  return err ~= "" and err or ("exited w/ " .. tostring(res.code))
end

-- most recently updated first
function M.sort(sessions)
  local list = vim.list_slice(sessions)
  table.sort(list, function(a, b)
    local au, bu = tonumber(a.updated) or 0, tonumber(b.updated) or 0
    if au ~= bu then
      return au > bu
    end
    return tostring(a.id) < tostring(b.id)
  end)
  return list
end

-- opencode lists the sessions of the project in cwd
function M.sessions(cb)
  M.run({ "opencode", "session", "list", "--format", "json" }, function(res)
    if res.code ~= 0 then
      return cb(nil, failure(res))
    end
    local ok, sessions = pcall(vim.json.decode, res.stdout or "", { luanil = { object = true } })
    if not ok or type(sessions) ~= "table" then
      return cb(nil, "couldn't read opencode's session list")
    end
    cb(M.sort(sessions))
  end)
end

local function ago(ms, now)
  local s = math.max(0, (now or os.time()) - math.floor((tonumber(ms) or 0) / 1000))
  if s < 60 then
    return "just now"
  elseif s < 3600 then
    return string.format("%dm ago", math.floor(s / 60))
  elseif s < 86400 then
    return string.format("%dh ago", math.floor(s / 3600))
  end
  return string.format("%dd ago", math.floor(s / 86400))
end

function M.format_item(s, now)
  local title = s.title and s.title ~= "" and s.title or s.id
  return string.format("%s  (%s)", title, ago(s.updated, now))
end

function M.pick(sessions, cb)
  local now = os.time()
  vim.ui.select(sessions, {
    prompt = "Send review to opencode session",
    format_item = function(s)
      return M.format_item(s, now)
    end,
  }, function(s)
    if s then
      cb(s)
    end
  end)
end

-- swapped out in tests, starts cmd detached w/o waiting on it, returns nil or the error
function M.spawn(cmd)
  -- no pipes, so it doesn't die writing to them once nvim is gone
  local ok, err = pcall(vim.system, cmd, { detach = true, stdout = false, stderr = false })
  -- drop the "vim/_core/system:461: " prefix
  return not ok and (tostring(err):gsub("^[^:]+:%d+: ", "")) or nil
end

-- fire and forget, the agent's progress is for the opencode TUI to show
function M.send(s, text)
  local title = s.title and s.title ~= "" and s.title or s.id
  local err = M.spawn({ "opencode", "run", "--session", s.id, text })
  if err then
    return notify(
      string.format("couldn't send the review to opencode session '%s': %s", title, err),
      vim.log.levels.ERROR
    )
  end
  notify(string.format("sent the review to opencode session '%s'", title))
end

function M.export(review)
  if vim.fn.executable("opencode") == 0 then
    error("opencode isn't installed, see https://opencode.ai", 0)
  end
  local text = table.concat(require("remark.exporters.text").lines(review), "\n")
  M.sessions(function(sessions, err)
    if not sessions then
      return notify("opencode export failed: " .. err, vim.log.levels.ERROR)
    end
    if #sessions == 0 then
      return notify("no opencode sessions in this project", vim.log.levels.WARN)
    end
    M.pick(sessions, function(s)
      M.send(s, text)
    end)
  end)
end

return M
