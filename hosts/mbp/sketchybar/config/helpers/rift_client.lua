-- Thin wrapper over rift.lua (Mach IPC) that survives rift restarts.
local rift = require("rift")

local M = {}

local client = nil
local subscriptions = {}

local function drop()
  if client then
    client:disconnect()
    client = nil
  end
end

local function attach(c)
  for _, sub in ipairs(subscriptions) do
    local ok, err = c:subscribe(sub.events, sub.callback)
    if not ok then
      print("[rift] subscribe failed: " .. tostring(err))
      return false
    end
  end
  client = c
  return true
end

-- Returns true when a (re)connection was established.
function M.connect()
  drop()
  local c = rift.connect()
  if not c then
    return false
  end
  if not attach(c) then
    c:disconnect()
    return false
  end
  return true
end

function M.connected()
  return client ~= nil
end

function M.subscribe(events, callback)
  subscriptions[#subscriptions + 1] = { events = events, callback = callback }
  if client then
    client:subscribe(events, callback)
  end
end

-- Sends a raw JSON request and returns the unwrapped `data` field.
function M.request(json)
  if not client and not M.connect() then
    return nil
  end
  local resp, err = client:send_request(json)
  if not resp then
    print("[rift] request failed: " .. tostring(err))
    drop()
    return nil
  end
  if resp.error ~= nil then
    print("[rift] request error: " .. tostring(resp.error.message or resp.error))
    return nil
  end
  return resp.data
end

function M.workspaces()
  return M.request('{"get_workspaces":{"space_id":null}}')
end

function M.switch_to_workspace(index)
  return M.request(
    string.format('{"execute_command":{"command":{"layout":{"switch_to_workspace":%d}}}}', index)
  )
end

return M
