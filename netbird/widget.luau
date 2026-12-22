--!nonstrict

local PANEL_ID = "cleboost/netbird:network"
local STATE_KEY = "nb_snapshot"
local COMMAND_KEY = "nb_command"

local snapshot = noctalia.state.get(STATE_KEY) or {
  installed = false,
  running = false,
  ip = "",
  peerCount = 0,
  peerConnected = 0,
}

local requestId = 0

local function render()
  local running = snapshot.running == true
  local compact = noctalia.getConfig("compact_mode") == true
  local showIp = noctalia.getConfig("show_ip") ~= false

  local children = {
    ui.image({
      path = running and "assets/netbird.svg" or "assets/netbird-grey.svg",
      width = 18,
      height = 15,
      fit = "contain",
    }),
  }

  if running and not compact and showIp and snapshot.ip ~= "" and not barWidget.isVertical() then
    table.insert(children, ui.label({ text = snapshot.ip }))
  end

  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = 6, align = "center" }, children))

  if not snapshot.installed then
    barWidget.setTooltip(noctalia.tr("widget.tooltip_missing"))
  elseif not running then
    barWidget.setTooltip(noctalia.tr("widget.tooltip_disconnected"))
  else
    barWidget.setTooltip(noctalia.tr("widget.tooltip_connected", {
      ip = snapshot.ip,
      connected = snapshot.peerConnected or 0,
      total = snapshot.peerCount or 0,
    }))
  end
end

noctalia.state.watch(STATE_KEY, function(value)
  if type(value) == "table" then
    snapshot = value
    render()
  end
end)

render()

function onClick()
  noctalia.togglePanel(PANEL_ID)
end

function onRightClick()
  requestId += 1
  noctalia.state.set(COMMAND_KEY, { action = "refresh", requestId = `widget-{requestId}` })
  noctalia.notify(noctalia.tr("title"), noctalia.tr("toast.refresh_requested"))
end

function onConfigChanged()
  render()
end
