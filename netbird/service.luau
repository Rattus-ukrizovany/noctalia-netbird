--!nonstrict
-- NetBird backend: polls `netbird status --json`, runs actions for the widget and panel.

local STATE_KEY = "nb_snapshot"
local COMMAND_KEY = "nb_command"
local RESULT_KEY = "nb_action_result"

local MAX_PEERS = 300

local snapshot = {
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
  managementUrl = "",
  adminUrl = "https://app.netbird.io/",
  pings = {},
  error = "",
  updatedAt = 0,
}

local installed = nil
local refreshPending = false
local actionBusy = false
local pingGeneration = 0

local function trim(value)
  return noctalia.string.trim(tostring(value or ""))
end

local function intervalMs()
  local seconds = tonumber(noctalia.getConfig("refresh_interval")) or 5
  seconds = math.max(2, math.min(120, math.floor(seconds)))
  return seconds * 1000
end

local function nowSec()
  local ms = noctalia.nowMs()
  if type(ms) == "number" and ms > 0 then
    return math.floor(ms / 1000)
  end
  return os.time()
end

local function stripCidr(ip)
  return (tostring(ip or ""):gsub("/.*$", ""))
end

local function normalizeUrl(raw)
  local url = trim(raw)
  if url == "" then
    return ""
  end
  if url:match("^[hH][tT][tT][pP][sS]?://") then
    return url
  end
  local isLocal = url:match("^localhost[:/]?") or url:match("^127%.0%.0%.1[:/]?")
    or url:match("^%[::1%]") or url == "localhost"
  return (isLocal and "http://" or "https://") .. url
end

local function adminUrl()
  local configured = normalizeUrl(noctalia.getConfig("management_url"))
  if configured ~= "" then
    return configured
  end
  if snapshot.managementUrl ~= "" then
    return snapshot.managementUrl
  end
  return "https://app.netbird.io/"
end

local function publish()
  snapshot.busy = actionBusy
  snapshot.adminUrl = adminUrl()
  snapshot.updatedAt = nowSec()
  noctalia.state.set(STATE_KEY, snapshot)
end

local function reportResult(command, ok, message)
  noctalia.state.set(RESULT_KEY, {
    requestId = command and command.requestId or "",
    action = command and command.action or "",
    ok = ok,
    message = message or "",
  })
end

-- Slim the payload in jq so the Luau decode stays well inside the CPU budget.
local STATUS_CMD = [[netbird status --json 2>/dev/null | jq -c '{
  management: (.management | {connected, url, managementUrl, address, endpoint} | with_entries(select(.value != null))),
  signal: {connected: .signal.connected},
  fqdn, netbirdIp,
  peers: {
    total: .peers.total,
    connected: .peers.connected,
    details: [(.peers.details // [])[] | {fqdn, netbirdIp, status, connectionType, transferReceived, transferSent}]
  }
}' 2>/dev/null]]

local function resetDisconnected()
  snapshot.running = false
  snapshot.ip = ""
  snapshot.fqdn = ""
  snapshot.peerCount = 0
  snapshot.peerConnected = 0
  snapshot.peers = {}
  snapshot.managementConnected = false
  snapshot.signalConnected = false
  snapshot.managementUrl = ""
  snapshot.pings = {}
end

local function firstUrl(management)
  for _, key in ipairs({ "url", "managementUrl", "address", "endpoint" }) do
    local url = normalizeUrl(management[key])
    if url ~= "" then
      return url
    end
  end
  return ""
end

local function parseStatus(data)
  local management = type(data.management) == "table" and data.management or {}
  local signal = type(data.signal) == "table" and data.signal or {}
  snapshot.managementConnected = management.connected == true
  snapshot.signalConnected = signal.connected == true
  snapshot.running = snapshot.managementConnected

  if not snapshot.running then
    resetDisconnected()
    return
  end

  snapshot.managementUrl = firstUrl(management)
  snapshot.ip = stripCidr(data.netbirdIp)
  snapshot.fqdn = tostring(data.fqdn or "")

  local peers = {}
  local details = type(data.peers) == "table" and data.peers.details or nil
  if type(details) == "table" then
    for _, peer in ipairs(details) do
      if type(peer) == "table" and #peers < MAX_PEERS then
        table.insert(peers, {
          fqdn = tostring(peer.fqdn or ""),
          ip = stripCidr(peer.netbirdIp),
          online = peer.status == "Connected",
          connectionType = tostring(peer.connectionType or ""),
          rx = tonumber(peer.transferReceived) or 0,
          tx = tonumber(peer.transferSent) or 0,
        })
      end
    end
  end

  table.sort(peers, function(a, b)
    if a.online ~= b.online then
      return a.online
    end
    return a.fqdn < b.fqdn
  end)

  snapshot.peers = peers
  snapshot.peerCount = tonumber(data.peers and data.peers.total) or #peers
  snapshot.peerConnected = tonumber(data.peers and data.peers.connected) or 0
end

local function runPings()
  if noctalia.getConfig("show_ping") ~= true or not snapshot.running then
    snapshot.pings = {}
    return
  end

  pingGeneration += 1
  local generation = pingGeneration
  local queue = {}
  for _, peer in ipairs(snapshot.peers) do
    if peer.online and peer.ip ~= "" then
      table.insert(queue, peer.ip)
    end
  end

  local results = {}
  local function step()
    if generation ~= pingGeneration then
      return
    end
    local ip = table.remove(queue, 1)
    if not ip then
      snapshot.pings = results
      publish()
      return
    end
    noctalia.runAsync({ "ping", "-c", "1", "-W", "2", ip }, function(result)
      if generation ~= pingGeneration then
        return
      end
      local avg = result.exitCode == 0 and tostring(result.stdout or ""):match("/([%d%.]+)/") or nil
      results[ip] = avg and string.format("%.1f", tonumber(avg)) or "timeout"
      step()
    end, 4000)
  end
  step()
end

local function refresh()
  if refreshPending then
    return
  end

  if installed == nil then
    installed = noctalia.commandExists("netbird")
  end
  snapshot.installed = installed

  if not installed then
    resetDisconnected()
    snapshot.loading = false
    snapshot.error = ""
    publish()
    return
  end

  refreshPending = true
  noctalia.runAsync(STATUS_CMD, function(result)
    refreshPending = false
    snapshot.loading = false
    snapshot.error = ""

    local stdout = trim(result.stdout)
    local data = nil
    if stdout ~= "" then
      local decoded = noctalia.json.decode(stdout)
      if type(decoded) == "table" then
        data = decoded
      end
    end

    if data then
      parseStatus(data)
    else
      resetDisconnected()
    end
    publish()
    runPings()
  end, 15000)
end

local function runAction(command, args, okMessage, timeoutMs)
  actionBusy = true
  publish()
  noctalia.runAsync(args, function(result)
    actionBusy = false
    local ok = result.exitCode == 0 and not result.timedOut
    if ok then
      noctalia.notify(noctalia.tr("title"), okMessage)
      reportResult(command, true, okMessage)
    else
      local detail = trim(result.stderr)
      local message = noctalia.tr("toast.failed") .. (detail ~= "" and (": " .. detail) or "")
      noctalia.notifyError(noctalia.tr("title"), message)
      reportResult(command, false, message)
    end
    refresh()
  end, timeoutMs or 30000)
end

local function inTerminal(cmd)
  if type(noctalia.runInTerminal) == "function" then
    noctalia.runInTerminal(cmd)
  end
end

local function shellQuote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function executeAction(command)
  if type(command) ~= "table" or type(command.action) ~= "string" then
    return
  end
  local action = command.action

  if action == "refresh" then
    refresh()
  elseif action == "toggle" then
    if not installed then
      return
    end
    if snapshot.running then
      runAction(command, { "netbird", "down" }, noctalia.tr("toast.disconnected"))
    else
      runAction(command, { "netbird", "up" }, noctalia.tr("toast.connected"))
    end
  elseif action == "up" then
    runAction(command, { "netbird", "up" }, noctalia.tr("toast.connected"))
  elseif action == "down" then
    runAction(command, { "netbird", "down" }, noctalia.tr("toast.disconnected"))
  elseif action == "copy" then
    local text = trim(command.text)
    if text ~= "" then
      noctalia.copyToClipboard(text, "text/plain")
      noctalia.notify(noctalia.tr("title"), noctalia.tr("toast.ip_copied", { text = text }))
    end
  elseif action == "ssh" then
    local host = trim(command.host)
    if host ~= "" then
      inTerminal("ssh " .. shellQuote(host))
    end
  elseif action == "ping" then
    local host = trim(command.host)
    if host ~= "" then
      local count = math.max(1, math.min(50, math.floor(tonumber(noctalia.getConfig("ping_count")) or 5)))
      inTerminal("ping -c " .. count .. " " .. shellQuote(host) .. "; echo; read -r -p 'Press Enter to close'")
    end
  elseif action == "open_admin" then
    noctalia.runAsync({ "xdg-open", adminUrl() })
  end
end

noctalia.state.watch(COMMAND_KEY, executeAction)
noctalia.setUpdateInterval(intervalMs())
refresh()

function update()
  noctalia.setUpdateInterval(intervalMs())
  refresh()
end

function onConfigChanged()
  noctalia.setUpdateInterval(intervalMs())
  refreshPending = false
  refresh()
end

-- noctalia msg plugin cleboost/netbird:service all <toggle|up|down|refresh>
function onIpc(event, _payload)
  if event == "toggle" or event == "up" or event == "down" or event == "refresh" then
    executeAction({ action = event, requestId = "ipc-" .. event })
  end
end
