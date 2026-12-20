#!/bin/sh
# Hub settings + device list, applied through Syncthing's REST API once Syncthing is up.
# Runs in the "configure" sidecar. devices.txt / stglobalignore come from ConfigMaps with a
# hash suffix, so editing them in git restarts the pod and this runs again.
set -u
CONF=/var/syncthing/config/config.xml
API=http://127.0.0.1:8384/rest
FOLDER=personal-vault
FOLDER_PATH=/var/syncthing/personal-vault
log() { echo "$(date -u +%FT%TZ) $*"; }
api() { curl -fsS -m 10 -H "X-API-Key: $KEY" "$@"; }

apply() {
  KEY=$(sed -n 's:.*<apikey>\(.*\)</apikey>.*:\1:p' "$CONF")
  [ -n "$KEY" ] || return 1
  api "$API/system/ping" >/dev/null || return 1

  # Private hub: no discovery, relays, NAT traversal, STUN, usage/crash reporting or
  # auto-upgrade. Devices connect to tcp:// or quic://10.77.1.204:22000 directly.
  api -X PATCH "$API/config/options" -d '{
    "listenAddresses": ["tcp://0.0.0.0:22000", "quic://0.0.0.0:22000"],
    "globalAnnounceEnabled": false, "localAnnounceEnabled": false,
    "relaysEnabled": false, "natEnabled": false,
    "stunServers": [], "stunKeepaliveStartS": 0, "announceLANAddresses": false,
    "urAccepted": -1, "crashReportingEnabled": false,
    "autoUpgradeIntervalH": 0, "startBrowser": false
  }' >/dev/null || return 1

  me=$(api "$API/system/status" | sed -n 's/.*"myID": *"\([^"]*\)".*/\1/p')
  [ -n "$me" ] || return 1
  devs="{\"deviceID\":\"$me\"}"
  while read -r name id _; do
    case "$name" in ''|\#*) continue ;; esac
    api -X PUT "$API/config/devices/$id" \
      -d "{\"deviceID\":\"$id\",\"name\":\"$name\",\"addresses\":[\"dynamic\"]}" >/dev/null \
      || { log "device $name: rejected (bad ID?)"; continue; }
    devs="$devs,{\"deviceID\":\"$id\"}"
    log "device $name: ok"
  done < /etc/syncthing-hub/devices.txt

  # The folder's ignore patterns live IN the folder (.stglobalignore, synced to every
  # device). Seed it once; after that it's edited like any note.
  mkdir -p "$FOLDER_PATH"
  [ -e "$FOLDER_PATH/.stglobalignore" ] || cp /etc/syncthing-hub/stglobalignore "$FOLDER_PATH/.stglobalignore"
  # .stignore itself never syncs: each device (this hub included) just includes the shared file
  [ -e "$FOLDER_PATH/.stignore" ] || echo '#include .stglobalignore' > "$FOLDER_PATH/.stignore"

  if ! api "$API/config/folders/$FOLDER" >/dev/null 2>&1; then
    api -X PUT "$API/config/folders/$FOLDER" \
      -d "{\"id\":\"$FOLDER\",\"label\":\"$FOLDER\",\"path\":\"$FOLDER_PATH\"}" >/dev/null || return 1
    log "folder $FOLDER: created"
  fi
  # Shared with exactly the devices in devices.txt. Staggered versioning on the hub only:
  # replaced/deleted files are kept in .stversions for up to 1 year (thinning out with age).
  api -X PATCH "$API/config/folders/$FOLDER" -d "{
    \"devices\": [$devs],
    \"versioning\": {\"type\": \"staggered\", \"params\": {\"maxAge\": \"31536000\"}, \"cleanupIntervalS\": 3600}
  }" >/dev/null || return 1
  log "hub device ID: $me"
}

until apply; do log "Syncthing not ready or a call failed; retrying in 5s"; sleep 5; done
log "configuration applied"
exec sleep 2147483647
