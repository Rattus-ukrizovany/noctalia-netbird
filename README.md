# NetBird plugin for Noctalia v5

[NetBird](https://netbird.io) VPN status, connect/disconnect and peer actions for [Noctalia](https://github.com/noctalia-dev/noctalia) v5. Port of the v4 QML plugin by Cleboost (MIT).

## Requirements

- Noctalia v5 (plugin API 24+)
- `netbird` installed, set up and logged in (`netbird up` once)
- `jq` and `xdg-open` on `PATH`

## Install

### Option A: add this repo as a source (recommended)

```sh
noctalia msg plugins source add netbird git https://github.com/Rattus-ukrizovany/noctalia-netbird
noctalia msg plugins update netbird
noctalia msg plugins enable cleboost/netbird
```

Or in the GUI: **Settings → Plugins → Add source**, kind `git`, paste the URL above, then toggle **NetBird** on.

Declarative alternative in `config.toml`:

```toml
[plugins]
enabled = ["cleboost/netbird"]

[[plugins.source]]
name     = "netbird"
kind     = "git"
location = "https://github.com/Rattus-ukrizovany/noctalia-netbird"
enabled  = true
```

### Option B: manual copy

```sh
git clone https://github.com/Rattus-ukrizovany/noctalia-netbird
mkdir -p ~/.local/share/noctalia/plugins
cp -r noctalia-netbird/netbird ~/.local/share/noctalia/plugins/
noctalia msg plugins enable cleboost/netbird
```

## Add the bar widget

Add `cleboost/netbird:status` to your bar's widget list (Settings → Bar, or your `config.toml`). Left-click opens the panel; right-click refreshes.

## Usage

```sh
noctalia msg panel-toggle cleboost/netbird:network
noctalia msg plugin cleboost/netbird:service all toggle   # or up / down / refresh
```

Settings live under **Settings → Plugins** (gear on the NetBird row). See [`netbird/README.md`](netbird/README.md) for the full list and v4 migration notes.

## Troubleshooting

- Widget greyed out: check `netbird status` works and the daemon runs (`netbird service start`).
- No status/peers: make sure `jq` is installed.
- Check logs for plugin errors, and confirm it is listed with `noctalia msg plugins list`.
