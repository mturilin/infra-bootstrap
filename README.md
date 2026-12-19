# infra-bootstrap

Public, unauthenticated home for the scripts that run on a machine **before**
the private [`mturilin/dotfiles`](https://github.com/mturilin/dotfiles) repo
can be cloned there: the new-machine **bootstrap** and the **remote-target seed
scripts** used by `spawn`, its provisioning folder (`spawn/`).

## New machine: bootstrap.sh

Run as your normal user (not root), in a terminal, on Arch, openSUSE or Ubuntu
(or a derivative, picked from `/etc/os-release`):

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/mturilin/infra-bootstrap/v4/bootstrap.sh)"
```

It installs git, gh and chezmoi, signs in to GitHub (`gh auth login`; the
script waits for it, then carries on), clones the dotfiles and declares the
machine (`chezmoi init mturilin`: profile and features, asked once), then runs
the clone's `spawn/prep-dev-<distro>.sh`. The next steps are in the dotfiles
README. Run it again after a failure: what is done already is skipped. Use
`bash -c "$(curl …)"`, not `curl … | bash`: the prompts need the terminal.
`PREP_ENABLE_SSHD=1` in front keeps sshd on (a remote controller);
`BOOTSTRAP_GH_USER` clones another user's dotfiles.

## Remote targets: prep-remote-*.sh

These scripts are the irreducible step that runs **on a fresh target** before
a `spawn` controller can take it over via SSH: ensure `sshd`, create a sudo
user with a password (when run as root), install the controller's SSH key,
put the user in the sudo group and let it use sudo with its password (a
wheel rule on Arch and openSUSE), and — on Arch — build `paru`. They never grant passwordless sudo: the controller's
`./spawn apply --host` asks for the user's password once. They are
deliberately self-contained (no repo clone, no Python on the target) so they
can be piped straight from `curl`; inputs come from env vars and the script
exits loudly if one is missing. The only prompt is the new user's password,
read from the terminal.

### Usage

Run on the target. Install the controller's key so it can log in —
`PREP_SSH_KEY_GH` pulls it from `github.com/<user>.keys`, or `PREP_SSH_KEY`
takes a literal key:

```bash
curl -fsSL https://raw.githubusercontent.com/mturilin/infra-bootstrap/v3/prep-remote-arch.sh \
  | PREP_SSH_KEY_GH=mturilin bash
#   ubuntu/suse: swap in prep-remote-ubuntu.sh / prep-remote-suse.sh
#   from a root shell, also create the login user:
#     curl -fsSL .../prep-remote-arch.sh | PREP_USER=<name> PREP_SSH_KEY_GH=mturilin bash
```

Pin to a tag (`v3`, …) rather than a branch for reproducible bootstraps.

#### Env vars

| Var | Meaning |
|---|---|
| `PREP_ENABLE_SSHD` | `1` (default) installs + enables sshd; `0` skips it. If skipped on a remote target the controller can't connect — rerun with `1`. |
| `PREP_IS_CONTROLLER` | `0` (default) = remote **target**: SSH key required, wheel sudo rule written (Arch, openSUSE). `1` = controller path: no key, no sudoers change. Used by `spawn`'s `prep-dev`; leave unset for curl\|bash targets. |
| `PREP_USER` | when run as root, the login user to create (required as root) |
| `PREP_SSH_KEY` | literal public key to authorize for the target user |
| `PREP_SSH_KEY_GH` | GitHub username; authorizes keys from `github.com/<user>.keys` |
| `PREP_SET_PASSWORD` | `1` to set the user's unix password (asked once, from the terminal). Required when the script creates the user: sudo asks for it. |

A new user created as root needs a password (`PREP_SET_PASSWORD=1`) and, on
a target, an SSH key (`PREP_SSH_KEY` / `PREP_SSH_KEY_GH`); otherwise the
script exits before changing anything. An existing user without a password
gets a warning: set one with `passwd`, or sudo cannot work for it.

### Examples

Env vars go **before** `bash` so they reach the piped script. Below, `URL` is
`https://raw.githubusercontent.com/mturilin/infra-bootstrap/v3` — pick the
script for the target's distro (`prep-remote-arch.sh` / `-ubuntu.sh` / `-suse.sh`).

```bash
# Existing login user — just authorize the controller's key (pulled from GitHub):
curl -fsSL "$URL/prep-remote-arch.sh" | PREP_SSH_KEY_GH=mturilin bash

# Existing user — authorize a literal key copied from the controller instead:
curl -fsSL "$URL/prep-remote-arch.sh" | PREP_SSH_KEY="ssh-ed25519 AAAA… you@laptop" bash

# Fresh box from a ROOT shell — create the login user (you type its password once,
# sudo will ask for it) and authorize the key:
curl -fsSL "$URL/prep-remote-arch.sh" | PREP_USER=deploy PREP_SET_PASSWORD=1 PREP_SSH_KEY_GH=mturilin bash

# Ubuntu / openSUSE target — same vars, just the matching script:
curl -fsSL "$URL/prep-remote-ubuntu.sh" | PREP_SSH_KEY_GH=mturilin bash
curl -fsSL "$URL/prep-remote-suse.sh"   | PREP_SSH_KEY_GH=mturilin bash
```

If you skip sshd on a remote target (`PREP_ENABLE_SSHD=0`), the script warns
that the controller can't connect — rerun without it (the default enables sshd).

## Source of truth

These files — scripts **and this README** — are **mirrored from the `spawn/`
folder of `mturilin/dotfiles`** (`spawn/bootstrap.sh`, `spawn/prep-remote-*.sh` and
`spawn/bootstrap/README.md`). Edit them there and let `spawn/publish-seeds`
sync them. Do not edit here directly; changes will be overwritten on the next
sync.
