#!/usr/bin/env bash
# Updates the server after "Update server" was pressed on GitHub, which moves the
# tag server-live. install.sh sets up a timer that runs this every five minutes.
#   update.sh                  updates if the button was pressed since the last time
#   update.sh --timer [PRESS]  sets up the timer; PRESS needs no update any more
set -euo pipefail

TAG=refs/tags/server-live
STATE=${KARTOMMY_STATE:-/var/lib/kartommy}
UNITS=${KARTOMMY_UNITS:-/etc/systemd/system}
LOCK=${KARTOMMY_LOCK:-/run/kartommy.lock}

# All in functions, because an update replaces this file while it runs.
main() {
  cd "$(dirname "$(readlink -f "$0")")"
  mkdir -p "$STATE"
  if [ "${1:-}" = --timer ]; then
    [ -z "${2:-}" ] || handled "$2"
    set_up_timer
    return
  fi
  # Not while install.sh or another update is busy.
  exec 9>"$LOCK"
  flock -n 9 || return 0
  update
}

# Every press makes a new tag, so pressing again tries the same version again.
handled() {
  echo "$1" > "$STATE/handled"
  rm -f "$STATE/tries"
}

health() {
  local port
  port=$(sed -n 's/^PORT=//p' .env)
  curl -fs -m 5 --noproxy '*' "http://127.0.0.1:${port:-8080}/healthz"
}

busy() { [[ $(health || true) == *'"busy":true'* ]]; }

# Waits until the server runs, with $1 in its version.
wait_until_up() {
  local answer
  for _ in $(seq "${KARTOMMY_PATIENCE:-60}"); do
    if answer=$(health) && [[ $answer == *"$1"* ]]; then return; fi
    sleep 1
  done
  return 1
}

update() {
  local press commit version running old image container name
  press=$(git ls-remote origin "$TAG" | cut -f1) || return 0
  if [ -z "$press" ] || [ "$press" = "$(cat "$STATE/handled" 2>/dev/null)" ]; then
    return
  fi
  if busy; then
    echo 'An update is ready. Waiting, because someone is driving live.'
    return
  fi

  git fetch -q origin "+$TAG:$TAG"
  press=$(git rev-parse "$TAG")
  commit=$(git rev-parse "$TAG^{commit}")
  running=$(health | sed -n 's/.*"version":"[^"]*(\([0-9a-f]*\))".*/\1/p') || true
  if [ -n "$running" ] && [[ $commit == "$running"* ]]; then
    echo "Version $running already runs."
    handled "$press"
    return
  fi

  # What to go back to. The files may be ahead of what runs, when an earlier
  # update was cut off.
  old=$(git rev-parse -q --verify "${running:-HEAD}^{commit}" || git rev-parse HEAD)
  container=$(docker compose ps -aq kartommy)
  name=$(docker compose config --images | head -n 1)
  image=
  # Without a name of its own, Docker drops the old image once the new one is built.
  if [ -n "$container" ] && docker image tag \
    "$(docker inspect --format '{{.Image}}' "$container")" "$name-previous"; then
    image=$name-previous
  fi

  if ! git reset -q --keep "$commit"; then
    handled "$press"
    echo 'Not updated: files of the server were changed by hand. See: git status' >&2
    return 1
  fi
  version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' ../pubspec.yaml)
  export KARTOMMY_VERSION="$version (${commit:0:7})"
  echo "Updating to $KARTOMMY_VERSION"

  if ! docker compose build -q; then
    go_back
    try_again "$press"
    return 1
  fi
  if busy; then
    go_back
    echo 'The update is built. Waiting, because someone started to drive live.'
    return
  fi

  # Whatever happens from here on, do not try this again by itself.
  handled "$press"
  if docker compose up -d --no-build && wait_until_up "(${commit:0:7})"; then
    echo "Updated to $KARTOMMY_VERSION"
    if [ -n "$image" ]; then docker image rm "$image" >/dev/null 2>&1 || true; fi
    # Every build leaves about as much behind as the last one. What no build used
    # for a week goes, so that the disk does not fill up.
    docker builder prune -f --filter until=168h >/dev/null 2>&1 || true
    bash ./update.sh --timer
    return
  fi

  docker compose logs --tail 20 >&2 || true
  if [ -z "$image" ]; then
    echo "$KARTOMMY_VERSION does not start, and there is no version to go back to." >&2
    return 1
  fi
  echo "$KARTOMMY_VERSION does not start. Going back." >&2
  go_back
  docker compose up -d --no-build
  if wait_until_up '"ok":true'; then
    echo 'The previous version runs again.' >&2
  else
    echo 'The previous version does not start either.' >&2
  fi
  return 1
}

# The files and the image as they were. Does not touch what runs.
go_back() {
  git reset -q --keep "$old"
  [ -z "$image" ] || docker image tag "$image" "$name"
}

# A build can fail because a download did.
try_again() {
  local press tries
  [ ! -e "$STATE/tries" ] || read -r press tries < "$STATE/tries"
  [ "${press:-}" = "$1" ] || tries=0
  tries=$((tries + 1))
  echo "$1 $tries" > "$STATE/tries"
  if [ "$tries" -lt 3 ]; then
    echo 'The new version could not be built. Trying again in a few minutes.' >&2
  else
    handled "$1"
    echo 'The new version could not be built. Press "Update server" to try again.' >&2
  fi
}

set_up_timer() {
  local new=
  if ! command -v systemctl >/dev/null || [ ! -d /run/systemd/system ]; then
    echo 'There is no systemd here, so the button on GitHub will not work.'
    return
  fi
  [ -e "$UNITS/kartommy-update.timer" ] || new=yes
  # Only messages of update.sh and failures go in the journal, not every start.
  cat > "$UNITS/kartommy-update.service" <<END
[Unit]
Description=Update the KarTommy server when asked on GitHub
Wants=network-online.target
After=network-online.target docker.service

[Service]
Type=oneshot
Environment=HOME=/root
ExecStart=/usr/bin/env bash "$PWD/update.sh"
SyslogLevel=notice
LogLevelMax=notice
END
  cat > "$UNITS/kartommy-update.timer" <<END
[Unit]
Description=Look every five minutes whether to update the KarTommy server

[Timer]
OnCalendar=*:0/5
AccuracySec=5s

[Install]
WantedBy=timers.target
END
  systemctl daemon-reload
  # Whoever turned it off wants it to stay off.
  if [ -n "$new" ]; then systemctl enable -q --now kartommy-update.timer; fi
}

main "$@"; exit
