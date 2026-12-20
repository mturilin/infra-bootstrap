#!/usr/bin/env bash
# What: Prepare a personal Linux machine for the dotfiles: git, gh, chezmoi and uv,
#       GitHub sign-in, the dotfiles clone (or an update of it) and the machine's
#       declaration. Then it prints the everyday commands that do the rest.
# Why: The dotfiles repo is private, so a fresh machine cannot clone it before it has
#      signed in to GitHub, and the tools that do that are not there yet. This is the
#      one step that has to come from outside: it is served publicly from
#      mturilin/infra-bootstrap. What comes after (spawn apply, the age key,
#      chezmoi apply) is left to the user on purpose: those are the commands they keep
#      using, so the README teaches them instead of hiding them in here.
# Design: Standalone (no repo clone, sources nothing); publish-seeds mirrors it from
#         spawn/ of the dotfiles repo, which stays the source of truth. Runs as the
#         normal user, sudo only for packages. Detects the distro from /etc/os-release.
#         Idempotent, so a failed or cancelled run is fixed by running it again:
#         installed tools are skipped, a signed-in gh is not asked again, an existing
#         clone is fast-forwarded (so a rerun after a fix gets the fix) and kept when it
#         cannot be, and chezmoi init keeps stored answers. Python is not installed:
#         spawn runs through uv, which fetches the Python the repo pins.
# Gotchas: Run as `bash -c "$(curl -fsSL URL)"`, not `curl URL | bash`: gh auth login
#          and chezmoi's questions read the terminal, which a pipe takes away. A
#          terminal is needed only when something has to be asked. Unattended (CI, a
#          container): GH_TOKEN, BOOTSTRAP_PROFILE and BOOTSTRAP_FEATURES
#          (/-separated, may be empty); BOOTSTRAP_REPO clones from elsewhere (a URL,
#          file:///path for a local clone; default the dotfiles of BOOTSTRAP_GH_USER,
#          default mturilin). Linux only (arch, suse, ubuntu and their derivatives).
#          Tools a distro has no package for (chezmoi and uv on Ubuntu) go to
#          /usr/local/bin, not ~/.local/bin: the shell that ran this must find them
#          for the next commands.
set -euo pipefail

GH_USER="${BOOTSTRAP_GH_USER:-mturilin}"
REPO="${BOOTSTRAP_REPO:-$GH_USER}"
PROFILE="${BOOTSTRAP_PROFILE:-}"

if [ -t 1 ]; then B=$'\033[1;34m'; Y=$'\033[1;33m'; R=$'\033[1;31m'; X=$'\033[0m'; else B=; Y=; R=; X=; fi
say()  { printf '%s==>%s %s\n' "$B" "$X" "$*"; }
warn() { printf '%sWARNING:%s %s\n' "$Y" "$X" "$*" >&2; }
die()  { printf '%sERROR:%s %s\n' "$R" "$X" "$*" >&2; exit 1; }
# Something is about to be asked: fail clearly instead of hanging or misreading a pipe.
need_tty() {
  [ -t 0 ] || die "$1 needs a terminal; run it as: bash -c \"\$(curl -fsSL <url>)\" (unattended: see the variables in the header)"
}
have() { command -v "$1" >/dev/null 2>&1; }

[ "$(id -u)" != "0" ] || die "run as your normal user (it uses sudo for packages), not as root"
[ -r /etc/os-release ] || die "no /etc/os-release; this script is for Linux (arch, suse, ubuntu)"

# shellcheck disable=SC1091
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" arch "*)                distro=arch ;;
  *" suse "*|*" opensuse "*) distro=suse ;;
  *" ubuntu "*|*" debian "*) distro=ubuntu ;;
  *) die "unsupported distro '${ID:-?}' (supported: arch, suse, ubuntu and their derivatives)" ;;
esac
say "Preparing ${PRETTY_NAME:-$ID} ($distro) for user $USER"

sudo -n true 2>/dev/null || need_tty "sudo's password prompt"
sudo -v || die "need sudo access"

# uv's own installer, for distros without a uv package: uv and uvx into /usr/local/bin;
# no shell profile is touched.
install_uv() {
  curl -LsSf https://astral.sh/uv/install.sh \
    | sudo env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh
}

say "Installing git, gh, chezmoi and uv"
case "$distro" in
  arch)
    sudo pacman -S --needed --noconfirm git github-cli chezmoi uv
    ;;
  suse)
    sudo zypper --non-interactive install -y git curl
    if ! have gh; then
      sudo zypper --non-interactive install -y gh 2>/dev/null || {
        zypper lr gh-cli >/dev/null 2>&1 \
          || sudo zypper --non-interactive addrepo https://cli.github.com/packages/rpm/gh-cli.repo gh-cli
        sudo zypper --non-interactive --gpg-auto-import-keys refresh gh-cli
        sudo zypper --non-interactive install -y gh
      }
    fi
    if ! have chezmoi; then
      sudo zypper --non-interactive install -y chezmoi 2>/dev/null \
        || { curl -fsLS get.chezmoi.io | sudo sh -s -- -b /usr/local/bin; }
    fi
    have uv || sudo zypper --non-interactive install -y uv 2>/dev/null || install_uv
    ;;
  ubuntu)
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends git curl ca-certificates
    if ! have gh; then
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg status=none
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
      sudo apt-get update -qq
      sudo apt-get install -y gh
    fi
    have chezmoi || { curl -fsLS get.chezmoi.io | sudo sh -s -- -b /usr/local/bin; }
    have uv || install_uv
    ;;
esac

say "Signing in to GitHub (the dotfiles repo is private)"
if [ -n "${GH_TOKEN:-}" ]; then
  echo "Using GH_TOKEN from the environment."
elif ! gh auth status >/dev/null 2>&1; then
  need_tty "gh auth login"
  echo "No browser here? Pick the web login and open the URL it prints on another device,"
  echo "or paste a token. The script waits for the login, then carries on."
  gh auth login
fi
gh auth setup-git

src="$(chezmoi source-path 2>/dev/null || echo "$HOME/.local/share/chezmoi")"
if [ -d "$src/.git" ]; then
  say "Updating the dotfiles clone ($src)"
  git -C "$src" pull --ff-only \
    || warn "could not fast-forward $src (local changes or a diverged branch); going on with it as it is"
fi

say "Declaring this machine (chezmoi init)"
init_args=()
[ -n "$PROFILE" ] && init_args+=(--promptChoice "profile=$PROFILE")
[ -n "${BOOTSTRAP_FEATURES+x}" ] && init_args+=(--promptMultichoice "features=$BOOTSTRAP_FEATURES")
config="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml"
if [ ! -s "$config" ] && [ -z "$PROFILE" ]; then
  need_tty "chezmoi init's questions (profile, features)"
fi
chezmoi init "${init_args[@]}" "$REPO"
src="$(chezmoi source-path)"
profile="$(sed -n 's/^ *profile *= *"\(.*\)"/\1/p' "$config" | head -1)"

say "Ready: $src, declared as '${profile:-?}'. Next, in this order:"
if [ "$profile" = server ]; then
  cat <<EOF
  cd $src/spawn
  ./spawn apply                      # packages and toolchains (sudo password once)
  ./spawn helper age-key-generate    # this server's own age key (then back it up)
  chezmoi init                       # makes that key the recipient
  chezmoi apply                      # the dotfiles
EOF
else
  cat <<EOF
  cd $src/spawn
  ./spawn apply                      # packages and toolchains (sudo password once)
  eval "\$(op signin)"                # 1Password, for the age key
  ./spawn helper age-key-install     # the age key, once per machine
  chezmoi apply                      # the dotfiles
EOF
fi
