local colors = require("colors")
local settings = require("settings")
local app_icons = require("helpers.app_icons")
local rift = require("helpers.rift_client")

-- Triggered by rift's run_on_start whenever the WM (re)starts.
sbar.add("event", "rift_ready")

local root = sbar.add("item", {
  icon = { drawing = false },
  label = { drawing = false },
  background = {
    color = colors.bg0,
    height = 28,
    corner_radius = 9,
    drawing = false,
  },
  padding_left = 6,
  padding_right = 0,
})

-- Workspace name -> { index, display_uuid, active, apps }, in rift's catalog order.
local order = {}
local workspaces = {}
local focused = nil
-- Display UUID -> sketchybar arrangement id.
local arrangement = {}

local items = {}
local rendered = {}

local function icon_line(apps)
  if #apps == 0 then
    return " —"
  end
  local icons = {}
  for i, app in ipairs(apps) do
    icons[i] = app_icons[app] or app_icons["Default"]
  end
  return " " .. table.concat(icons, " ")
end

local function render(name)
  local ws = workspaces[name]
  local item = items[name]
  if not ws or not item then
    return
  end

  local display = ws.display_uuid and arrangement[ws.display_uuid]
  local is_focused = focused == name
  local show = display ~= nil and (#ws.apps > 0 or ws.active or is_focused)
  local label = icon_line(ws.apps)

  local key = table.concat({
    tostring(display),
    tostring(show),
    tostring(ws.active),
    tostring(is_focused),
    label,
  }, "\0")
  if rendered[name] == key then
    return
  end
  rendered[name] = key

  item:set({
    display = display or "active",
    drawing = display ~= nil,
    icon = { drawing = show, highlight = is_focused },
    label = { drawing = show, highlight = is_focused, string = label },
    background = { drawing = ws.active },
    padding_left = show and 1 or 0,
    padding_right = show and 1 or 0,
  })
end

local function render_all()
  for _, name in ipairs(order) do
    render(name)
  end
end

local function create_item(name)
  local item = sbar.add("item", "workspace." .. name, {
    icon = {
      color = colors.with_alpha(colors.white, 0.6),
      highlight_color = colors.white,
      drawing = false,
      font = { family = settings.font.numbers },
      string = name,
      padding_left = 10,
      padding_right = 5,
    },
    label = {
      padding_right = 10,
      color = colors.with_alpha(colors.white, 0.6),
      highlight_color = colors.white,
      font = "sketchybar-app-font:Regular:16.0",
      y_offset = -1,
      drawing = false,
    },
    padding_right = 0,
    padding_left = 0,
    background = {
      color = colors.bg3,
      height = 28,
      drawing = false,
    },
    blur_radius = 30,
  })
  item:subscribe("mouse.clicked", function()
    local ws = workspaces[name]
    if ws then
      rift.switch_to_workspace(ws.index)
    end
  end)
  return item
end

-- Recreates the items only when the set or order of workspaces changes.
local function sync_items(names)
  local same = #names == #order
  for i = 1, #names do
    same = same and names[i] == order[i]
  end
  if same then
    return
  end

  for _, name in ipairs(order) do
    sbar.remove("workspace." .. name)
  end
  items, rendered = {}, {}
  for _, name in ipairs(names) do
    items[name] = create_item(name)
  end
  order = names
end

local function refresh_displays()
  arrangement = {}
  for _, display in ipairs(sbar.query("displays") or {}) do
    arrangement[display.UUID:upper()] = math.floor(display["arrangement-id"])
  end
end

local function refresh()
  local data = rift.workspaces()
  if not data then
    return
  end

  local names = {}
  local next_workspaces = {}
  local next_focused = nil
  for i, ws in ipairs(data) do
    local apps = {}
    for j, window in ipairs(ws.windows or {}) do
      apps[j] = window.app_name
    end
    names[i] = ws.name
    next_workspaces[ws.name] = {
      index = math.floor(ws.index),
      display_uuid = ws.display_uuid and ws.display_uuid:upper(),
      active = ws.is_active,
      apps = apps,
    }
    if ws.is_focused then
      next_focused = ws.name
    end
  end

  sync_items(names)
  workspaces = next_workspaces
  focused = next_focused or focused
  render_all()
end

-- Coalesces bursts of rift events into a single query.
local refresh_pending = false
local function schedule_refresh()
  if refresh_pending then
    return
  end
  refresh_pending = true
  sbar.delay(0.03, function()
    refresh_pending = false
    refresh()
  end)
end

-- Applies a workspace switch immediately; the follow-up query reconciles the rest.
local function on_workspace_changed(event)
  local target = workspaces[event.workspace_name]
  if target then
    local display = event.display_uuid and event.display_uuid:upper() or target.display_uuid
    for _, ws in pairs(workspaces) do
      if ws.display_uuid == display then
        ws.active = false
      end
    end
    target.display_uuid = display
    target.active = true
    focused = event.workspace_name
    render_all()
  end
  schedule_refresh()
end

local function on_focused_window_changed(event)
  if workspaces[event.workspace_name] and focused ~= event.workspace_name then
    focused = event.workspace_name
    render_all()
  end
  schedule_refresh()
end

rift.subscribe({ "workspace_changed" }, function(env)
  on_workspace_changed(env.DATA)
end)
rift.subscribe({ "focused_window_changed" }, function(env)
  on_focused_window_changed(env.DATA)
end)
rift.subscribe({ "windows_changed", "config_changed" }, schedule_refresh)

root:subscribe("rift_ready", function()
  if rift.connect() then
    refresh()
  end
end)
root:subscribe("display_change", function()
  refresh_displays()
  rendered = {}
  schedule_refresh()
end)
root:subscribe("system_woke", schedule_refresh)

refresh_displays()
refresh()
