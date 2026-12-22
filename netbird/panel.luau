--!nonstrict
-- NetBird network panel.

local STATE_KEY = "nb_snapshot"
local COMMAND_KEY = "nb_command"
local RESULT_KEY = "nb_action_result"

local COLOR_OK = "#73c936"
local COLOR_OFF = "#8a8a8a"

local snapshot = noctalia.state.get(STATE_KEY) or {
  installed = false,
  loading = true,
  busy = false,
  running = false,
  ip = "",
  fqdn = "",
  peerCount = 0,
  peerConnected = 0,
  peers = {},
  managementConnected = false,
  signalConnected = false,
  pings = {},
  error = "",
  updatedAt = 0,
}

local selectedIp = ""
local requestCounter = 0
local feedback = ""
local feedbackError = false
local dirty = true

local render

local function tr(key, subst)
  return noctalia.tr(key, subst)
end

local function send(action, values)
  requestCounter += 1
  local command = { action = action, requestId = `panel-{requestCounter}` }
  if type(values) == "table" then
    for k, v in pairs(values) do
      command[k] = v
    end
  end
  noctalia.state.set(COMMAND_KEY, command)
end

local function formatBytes(n)
  n = tonumber(n) or 0
  if n >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
  return tostring(math.floor(n))
end

local function hostOf(peer)
  return peer.fqdn ~= "" and peer.fqdn or peer.ip
end

local function runPeerAction(action, peer)
  if action == "ssh" then
    send("ssh", { host = hostOf(peer) })
  elseif action == "ping" then
    send("ping", { host = peer.ip ~= "" and peer.ip or peer.fqdn })
  elseif peer.ip ~= "" then
    send("copy", { text = peer.ip })
  end
end

local function selectedPeer()
  for _, p in ipairs(snapshot.peers or {}) do
    if p.ip == selectedIp then
      return p
    end
  end
  return nil
end

local function statusDot(ok)
  return ui.box({ width = 8, height = 8, radius = 4, fill = ok and COLOR_OK or COLOR_OFF })
end

local function peerRows()
  local rows = {}
  local hideOffline = noctalia.getConfig("hide_disconnected") == true
  local defaultAction = tostring(noctalia.getConfig("default_peer_action") or "copy-ip")

  for _, p in ipairs(snapshot.peers or {}) do
    if p.online or not hideOffline then
      local ping = snapshot.pings and snapshot.pings[p.ip] or nil
      local parts = { p.fqdn ~= "" and p.fqdn or p.ip }
      if p.ip ~= "" and p.fqdn ~= "" then
        table.insert(parts, p.ip)
      end
      if p.online and p.connectionType ~= "" then
        table.insert(parts, p.connectionType)
      end
      if ping then
        table.insert(parts, ping == "timeout" and tr("panel.timeout") or (ping .. " ms"))
      end

      table.insert(rows, ui.button({
        key = "peer-" .. p.ip .. p.fqdn,
        text = table.concat(parts, "  ·  "),
        glyph = p.online and "circle-check" or "circle-off",
        variant = p.ip == selectedIp and "primary" or "outline",
        selected = p.ip == selectedIp,
        contentAlign = "start",
        onClick = function()
          selectedIp = p.ip
          feedback = ""
          runPeerAction(defaultAction, p)
          render()
        end,
      }))
    end
  end

  if #rows == 0 then
    table.insert(rows, ui.label({
      text = tr("panel.no_peers"),
      color = "on_surface_variant",
      align = "center",
    }))
  end
  return rows
end

local function peerActions()
  local p = selectedPeer()
  if not p then
    return ui.column({ visible = false }, {})
  end
  return ui.column({ gap = 6 }, {
    ui.label({
      text = `{hostOf(p)}  ·  ↓ {formatBytes(p.rx)}  ↑ {formatBytes(p.tx)}`,
      fontSize = 11,
      color = "on_surface_variant",
      maxLines = 2,
    }),
    ui.row({ gap = 6 }, {
      ui.button({ text = tr("actions.copy_ip"), glyph = "copy", variant = "outline", enabled = p.ip ~= "", onClick = function() runPeerAction("copy-ip", p) end }),
      ui.button({ text = tr("actions.copy_fqdn"), glyph = "copy", variant = "ghost", enabled = p.fqdn ~= "", onClick = function() send("copy", { text = p.fqdn }) end }),
      ui.button({ text = tr("actions.ssh"), glyph = "terminal-2", variant = "outline", onClick = function() runPeerAction("ssh", p) end }),
      ui.button({ text = tr("actions.ping"), glyph = "activity", variant = "outline", onClick = function() runPeerAction("ping", p) end }),
    }),
  })
end

render = function()
  dirty = false
  local running = snapshot.running == true

  local notes = {}
  if not snapshot.installed then
    table.insert(notes, ui.label({ text = tr("panel.not_installed"), color = "error", maxLines = 3 }))
  end
  if snapshot.loading then
    table.insert(notes, ui.label({ text = tr("panel.loading"), color = "on_surface_variant" }))
  end
  if snapshot.busy then
    table.insert(notes, ui.label({ text = tr("panel.busy"), color = "primary" }))
  end
  if feedback ~= "" then
    table.insert(notes, ui.label({
      text = feedback,
      color = feedbackError and "error" or "tertiary",
      maxLines = 3,
    }))
  end

  local subtitle = running
    and (snapshot.fqdn ~= "" and snapshot.fqdn or snapshot.ip)
    or tr("panel.not_connected")
  if running and snapshot.fqdn ~= "" and snapshot.ip ~= "" then
    subtitle = `{snapshot.fqdn}  ·  {snapshot.ip}`
  end

  local body = {}
  if running then
    table.insert(body, ui.row({ gap = 14, align = "center" }, {
      statusDot(snapshot.managementConnected),
      ui.label({ text = tr("panel.management"), fontSize = 11, color = "on_surface_variant" }),
      statusDot(snapshot.signalConnected),
      ui.label({ text = tr("panel.signal"), fontSize = 11, color = "on_surface_variant" }),
      ui.spacer({ flexGrow = 1 }),
      ui.label({
        text = tr("panel.peers", { connected = snapshot.peerConnected or 0, total = snapshot.peerCount or 0 }),
        fontSize = 11,
        color = "on_surface_variant",
      }),
    }))
    table.insert(body, ui.scroll({ flexGrow = 1, gap = 6, align = "stretch" }, peerRows()))
    table.insert(body, peerActions())
  end

  panel.render(ui.column({ flexGrow = 1, gap = 10 }, {
    ui.row({ align = "center", gap = 10 }, {
      ui.image({
        path = running and "assets/netbird.svg" or "assets/netbird-grey.svg",
        width = 32,
        height = 26,
        fit = "contain",
      }),
      ui.column({ flexGrow = 1, gap = 0 }, {
        ui.label({ text = tr("title"), fontSize = 18, fontWeight = "bold" }),
        ui.label({ text = subtitle, fontSize = 11, color = "on_surface_variant", maxLines = 1 }),
      }),
      ui.button({ glyph = "external-link", variant = "ghost", tooltip = tr("actions.admin_console"), onClick = "onAdmin" }),
      ui.button({ glyph = "refresh", variant = "ghost", tooltip = tr("actions.refresh"), onClick = "onRefresh" }),
      ui.button({ glyph = "close", onClick = "onClose" }),
    }),
    ui.button({
      text = running and tr("actions.disconnect") or tr("actions.connect"),
      glyph = running and "plug-off" or "plug",
      variant = running and "outline" or "primary",
      enabled = snapshot.installed == true and snapshot.busy ~= true,
      onClick = "onToggle",
    }),
    ui.column({ gap = 3, align = "stretch" }, notes),
    ui.column({ flexGrow = 1, gap = 8, align = "stretch" }, body),
    ui.label({
      text = (snapshot.updatedAt or 0) > 0
        and tr("panel.updated", { time = noctalia.formatTime("%H:%M:%S", snapshot.updatedAt) })
        or "",
      color = "on_surface_variant",
      fontSize = 11,
    }),
  }))
end

noctalia.state.watch(STATE_KEY, function(value)
  if type(value) ~= "table" then return end
  snapshot = value
  dirty = true
end)

noctalia.state.watch(RESULT_KEY, function(result)
  if type(result) ~= "table" then return end
  if type(result.requestId) ~= "string" or not result.requestId:match("^panel%-") then return end
  feedback = result.ok == true and "" or tostring(result.message or "")
  feedbackError = result.ok ~= true
  dirty = true
end)

panel.setWantsSecondTicks(true)

function onOpen(_context)
  feedback = ""
  selectedIp = ""
  send("refresh")
  render()
end

function update()
  if dirty then render() end
end

function onClose() panel.close() end
function onRefresh() send("refresh") end
function onAdmin() send("open_admin") end
function onToggle() send("toggle") end
