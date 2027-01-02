#!/usr/bin/env bash
# Installs the KarTommy server on Debian 12 or 13, with Docker if it is missing.
# Run it again to update, or to change the settings with: --configure
set -euo pipefail

DIR=${KARTOMMY_DIR:-/opt/kartommy}
REPO=${KARTOMMY_REPO:-https://github.com/VladislovePT/kartommy.git}

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
fail() { printf '\n\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

# All in functions, so that a download cut off half-way does nothing.
main() {
  local pressed
  [ "$(id -u)" = 0 ] || fail 'Run this as root.'
  # shellcheck source=/dev/null
  . /etc/os-release
  [ "${ID:-}" = debian ] || fail "This installer is for Debian, not ${ID:-this system}."

  export DEBIAN_FRONTEND=noninteractive
  say 'Installing what is needed'
  apt-get update -q
  apt-get install -yq ca-certificates curl git
  docker compose version >/dev/null 2>&1 || install_docker
  check_docker

  # Not while update.sh is busy.
  exec 9>/run/kartommy.lock
  flock 9
  # This install includes everything the button on GitHub asked for until now.
  pressed=$(git ls-remote "$REPO" refs/tags/server-live | cut -f1)

  say "Downloading KarTommy to $DIR"
  if [ -d "$DIR/.git" ]; then
    git -C "$DIR" pull --ff-only
  else
    git clone --depth 1 "$REPO" "$DIR"
  fi
  cd "$DIR/server"
  if [ ! -f .env ] || [ "${1:-}" = --configure ]; then configure; fi

  say 'Building and starting the server (the first time takes a few minutes)'
  KARTOMMY_VERSION="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' ../pubspec.yaml) ($(git rev-parse HEAD | cut -c 1-7))"
  export KARTOMMY_VERSION
  docker compose up -d --build
  wait_until_up
  bash ./update.sh --timer "$pressed"
}

# As described on https://docs.docker.com/engine/install/debian/
install_docker() {
  say 'Installing Docker'
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  cat > /etc/apt/sources.list.d/docker.sources <<END
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $VERSION_CODENAME
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
END
  apt-get update -q
  apt-get install -yq docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin
}

check_docker() {
  say 'Checking that Docker can run containers'
  if ! docker info >/dev/null 2>&1 && command -v systemctl >/dev/null; then
    systemctl enable --now docker || true
  fi
  local out
  if out=$(docker run --rm hello-world 2>&1); then return; fi
  printf '%s\n' "$out" >&2
  if grep -qa container=lxc /proc/1/environ 2>/dev/null; then
    fail 'Docker cannot start containers inside this LXC container.
On Proxmox, open the container > Options > Features, turn on "Nesting" and
"keyctl", restart the container and run this again. If it still fails, update the
Proxmox host first.'
  fi
  fail 'Docker does not work here. The message above says why.'
}

# Reads from the terminal, because the script itself may come through a pipe.
ask() {
  local answer
  read -r -p "$1" answer </dev/tty || fail 'Run this in a terminal.'
  printf '%s' "$answer" | tr -d '[:space:]'
}

yes_or_no() {
  while :; do
    case $(ask "$1 (y/n): ") in
      [yY]*) return 0 ;;
      [nN]*) return 1 ;;
    esac
  done
}

configure() {
  local url google microsoft passwords=off sign_up=code bind=0.0.0.0 admins kept
  say 'How people sign in. Nothing you type here is a secret.'
  while :; do
    url=$(ask 'Address of this server (for example kart.example.com): ')
    url=${url,,}
    url=${url#https://}
    url=${url%%/*}
    [[ $url =~ ^[a-z0-9-]+(\.[a-z0-9-]+)+$ ]] && break
    echo 'That does not look like an address.'
  done
  echo 'The next two come from step 1 and 2 of the setup in server/README.md.'
  while :; do
    while :; do
      google=$(ask 'Google client ID, or nothing for no login with Google: ')
      [[ -z $google || $google =~ ^[A-Za-z0-9-]+\.apps\.googleusercontent\.com$ ]] && break
      echo 'It ends in .apps.googleusercontent.com.'
    done
    while :; do
      microsoft=$(ask 'Microsoft application (client) ID, or nothing: ')
      [[ -z $microsoft || $microsoft =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]] && break
      echo 'It looks like 00001111-aaaa-2222-bbbb-3333cccc4444.'
    done
    if yes_or_no 'Can people also have a username and password here?'; then passwords=on; fi
    [ -n "$google$microsoft" ] || [ "$passwords" = on ] && break
    echo 'Then nobody could sign in. Choose at least one.'
  done
  if ! yes_or_no 'Does somebody new need the code of a friend? With "n", anyone can join'; then
    sign_up=open
  fi
  if yes_or_no 'Does cloudflared run on this same machine?'; then bind=127.0.0.1; fi
  admins=$(ask 'Who approves tracks that people send in? Email addresses with a comma between, or nothing: ')
  # What was set by hand stays, and so does Cloudflare Access until you remove it.
  kept=$(grep -E '^(STORAGE_|ACCESS_|PORT=)' .env 2>/dev/null || true)
  cat > .env <<END
PUBLIC_URL=https://$url
GOOGLE_CLIENT_ID=$google
MICROSOFT_CLIENT_ID=$microsoft
PASSWORDS=$passwords
SIGN_UP=$sign_up
BIND=$bind
ADMINS=${admins,,}
$kept
END
}

wait_until_up() {
  local port host
  port=$(sed -n 's/^PORT=//p' .env)
  port=${port:-8080}
  for _ in $(seq 30); do
    if curl -fs --noproxy '*' "http://127.0.0.1:$port/healthz" >/dev/null; then
      host=localhost
      if grep -q '^BIND=0.0.0.0' .env; then
        host=$(hostname -I | awk '{print $1}')
      fi
      say 'The server is running.'
      cat <<END
1. In your Cloudflare Tunnel, point your address at:  http://$host:$port
2. In the app: Settings > Sync with your server, and sign in.

To update, press "Run workflow" on
https://github.com/VladislovePT/kartommy/actions/workflows/server.yml
or run this installer again. Your data is kept.
END
      return
    fi
    sleep 1
  done
  docker compose logs --tail 20
  fail 'The server did not start. The messages above say why.'
}

main "$@"
