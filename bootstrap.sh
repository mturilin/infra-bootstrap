#!/usr/bin/env bash
# What: Bootstrap a fresh personal machine: git, gh and chezmoi, GitHub sign-in, the
#       dotfiles clone with the machine's declaration, then the repo's prep-dev script.
# Why: The dotfiles repo is private, and the scripts that sign in to GitHub live inside
#      it, so a fresh machine could not clone it. This is the one step that has to come
#      from outside: it is served publicly from mturilin/infra-bootstrap.
# Design: Standalone (no repo clone, sources nothing); publish-seeds mirrors it from
#         spawn/ of the dotfiles repo, which stays the source of truth. Runs as the
#         normal user, sudo only for packages. Detects the distro from /etc/os-release
#         and hands over to the matching prep-dev-<distro>.sh in the clone, which does
#         the rest (paru on Arch, spawn's venv); its gh and chezmoi steps are no-ops by
#         then. Stops before `spawn apply` and the 1Password steps, which are
#         interactive and are rerun by hand when they fail. Idempotent, so a failed
#         or cancelled run is fixed by running it again: installed packages are
#         skipped, a signed-in gh is not asked again, an existing clone is kept
#         (chezmoi init does not clone again) and stored answers are not asked again.
# Gotchas: Run as `bash -c "$(curl -fsSL URL)"`, not `curl URL | bash`: gh auth login
#          and chezmoi's profile/features questions read the terminal, which a pipe
#          takes away. Linux only (arch, suse, ubuntu and their derivatives). Override
#          the GitHub user with BOOTSTRAP_GH_USER. Where the distro has no chezmoi
#          package (Ubuntu), it goes to /usr/local/bin, not ~/.local/bin: the shell
#          that ran this must find it for the later `chezmoi apply`.
set -euo pipefail

GH_USER="${BOOTSTRAP_GH_USER:-mturilin}"

if [ -t 1 ]; then B=$'\033[1;34m'; R=$'\033[1;31m'; X=$'\033[0m'; else B=; R=; X=; fi
say() { printf '%s==>%s %s\n' "$B" "$X" "$*"; }
die() { printf '%sERROR:%s %s\n' "$R" "$X" "$*" >&2; exit 1; }

[ "$(id -u)" != "0" ] || die "run as your normal user (it uses sudo for packages), not as root"
[ -t 0 ] || die "stdin is not a terminal; run it as: bash -c \"\$(curl -fsSL <url>)\""
[ -r /etc/os-release ] || die "no /etc/os-release; this script is for Linux (arch, suse, ubuntu)"

# shellcheck disable=SC1091
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" arch "*)               distro=arch ;;
  *" suse "*|*" opensuse "*) distro=suse ;;
  *" ubuntu "*|*" debian "*) distro=ubuntu ;;
  *) die "unsupported distro '${ID:-?}' (supported: arch, suse, ubuntu and their derivatives)" ;;
esac
say "Bootstrapping ${PRETTY_NAME:-$ID} as $distro, user $USER"

sudo -v || die "need sudo access"

say "Installing git, gh and chezmoi"
case "$distro" in
  arch)
    sudo pacman -S --needed --noconfirm git github-cli chezmoi
    ;;
  suse)
    sudo zypper --non-interactive install -y git curl
    if ! command -v gh >/dev/null 2>&1; then
      sudo zypper --non-interactive install -y gh 2>/dev/null || {
        zypper lr gh-cli >/dev/null 2>&1 \
          || sudo zypper --non-interactive addrepo https://cli.github.com/packages/rpm/gh-cli.repo gh-cli
        sudo zypper --non-interactive --gpg-auto-import-keys refresh gh-cli
        sudo zypper --non-interactive install -y gh
      }
    fi
    if ! command -v chezmoi >/dev/null 2>&1; then
      sudo zypper --non-interactive install -y chezmoi 2>/dev/null \
        || { curl -fsLS get.chezmoi.io | sudo sh -s -- -b /usr/local/bin; }
    fi
    ;;
  ubuntu)
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends git curl ca-certificates
    if ! command -v gh >/dev/null 2>&1; then
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg status=none
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
      sudo apt-get update -qq
      sudo apt-get install -y gh
    fi
    if ! command -v chezmoi >/dev/null 2>&1; then
      curl -fsLS get.chezmoi.io | sudo sh -s -- -b /usr/local/bin
    fi
    ;;
esac

say "Signing in to GitHub (the dotfiles repo is private)"
if ! gh auth status >/dev/null 2>&1; then
  echo "No browser here? Pick the web login anyway and open the URL it prints on"
  echo "another device, or paste a token. The script waits, then carries on."
  gh auth login
fi
gh auth setup-git

say "Cloning the dotfiles and declaring this machine (chezmoi init $GH_USER)"
chezmoi init "$GH_USER"
spawn_dir="$(chezmoi source-path)/spawn"
[ -x "$spawn_dir/prep-dev-$distro.sh" ] || die "no $spawn_dir/prep-dev-$distro.sh in the clone"

say "Handing over to prep-dev-$distro.sh"
cd "$spawn_dir"
exec "./prep-dev-$distro.sh"
