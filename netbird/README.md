# NetBird

Show NetBird VPN status in the bar and manage the connection and peers from a panel. Ported from the v4 plugin.

> Community plugin built on the NetBird CLI; not affiliated with NetBird GmbH.

## Plugin

| Field | Value |
| --- | --- |
| ID | `cleboost/netbird` |
| Entries | Bar widget: `status`; panel: `network`; service: `service` |

## Requirements

Install `netbird` (set up and authenticated), `jq` and `xdg-open` on `PATH`. A terminal is needed for SSH/ping actions (`$TERMINAL` or auto-discovered).

## Usage

Add the `cleboost/netbird:status` bar widget. Left-click opens the panel (connect/disconnect, peers, admin console); right-click refreshes. Clicking a peer runs the configured default action; selecting one shows copy/SSH/ping buttons.

```sh
noctalia msg panel-toggle cleboost/netbird:network
noctalia msg plugin cleboost/netbird:service all toggle   # also: up, down, refresh
```

## Settings

| Setting | Default | Description |
| --- | --- | --- |
| `refresh_interval` | 5 | Seconds between status checks |
| `show_ping` | false | Ping connected peers each refresh |
| `ping_count` | 5 | Packets for the panel ping action |
| `hide_disconnected` | false | Hide offline peers |
| `default_peer_action` | copy-ip | `copy-ip`, `ssh` or `ping` |
| `management_url` | "" | Override admin console URL |
| `compact_mode` (widget) | false | Icon only |
| `show_ip` (widget) | true | Show IP in the bar |

## Migrating from v4

Settings moved from camelCase to snake_case, the refresh interval is now in seconds, and IPC uses `noctalia msg plugin` instead of `qs ipc`.
