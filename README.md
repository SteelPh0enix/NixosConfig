# nixos-config

The `main-pc` branch: NixOS and home-manager for `steelph0enix-pc` (`192.168.0.150`, the name
`steelph0enix.pc` on the LAN) — a self-built desktop, Ryzen 9 5900X (Zen 3: AVX2, no AVX-512) with a
Radeon RX 7900 XT driven by RADV, 31 GiB RAM, zram instead of a swap partition, ext4 root plus three
extra drives mounted under `/mnt`. It is the household's small-model host: the llama.cpp server on
this box serves the subagents of *both* machines.

The other branch, `framework-pc`, builds `RX-78-FPC` (`192.168.0.185`, `steelph0enix.framework`) —
the DNS and ad-blocking box, the ROCm host, the one with the tunnels. The two branches split long ago
and were never merged: 547 commits here are missing there, 988 there are missing here. The pi config
is the exception — it is kept identical on purpose.

## What comes from the other box

| thing | where it actually is |
|---|---|
| DNS, and the LAN names | AdGuard on `192.168.0.185`; `steelph0enix.framework` and `search.framework` are also written into `nixos/networking.nix` as `hosts` entries, so they resolve even without it |
| pi's default provider `framework` | `steelph0enix.framework:51536` — that box's one LLM endpoint: its qwen-next, or its Vulkan server once a preset is named. API key read from `secrets/` at request time |
| SearXNG for pi's and omp's web search | `search.framework:7777`, built from `settings.searchDomain`/`searxngPort` and exported as `SEARXNG_URL` (pi) or `searxng.endpoint` (omp) |

What this box gives back: `llama-pc` (`steelph0enix.pc:51536`), the server every subagent — on either
machine — runs on.

## Layout

| path | what lives there |
|---|---|
| `nix/settings.nix` | merges the four tables below; every module receives the result as `settings` |
| `nix/settings/` | `identity` (user, host id, checkouts), `paths` (weights, presets), `host` (LAN names, ports), `llm` (backend, resident models) |
| `nix/` | overlays (`llama-cpp`, `flashpoint`, `ltrace`, a rust toolchain), the shared dev-tool list, nixpkgs config |
| `nixos/` | boot and kernel, hardware, users, packages, services; `nixos/networking.nix` holds the firewall, the `hosts` entries and hostname |
| `nixos/services/` | `llama-server-vulkan/`, `llama-server-rocm/`, `llama-logs/`, `printing.nix` and `tuned.nix` |
| `nixos/desktop.nix` | the system half of the desktop: niri, the Noctalia greeter on greetd, gnome-keyring, UPower, SSH askpass |
| `home-manager/` | the user: fish, packages, fonts, nixvim, `niri/` (layout, keybinds, rules), `noctalia.nix` (shell + theme templates), `swaybg.nix` (static wallpaper), theming, xdg, vesktop, flashpoint, pi |
| `secrets/` | gitignored, copied in by hand; on this box it holds one file (see below) |

## Rebuild

`nh` is pointed at this repo (`programs.nh.flake`), and it refuses to build for a host other than
`networking.hostName`. The box keeps its own checkout at `~/nixos-config`, on this branch.

```bash
nh os switch                    # build and activate
nh os boot                      # build and make it the default boot entry; switch on reboot
```

Home-manager is wired in as a NixOS module (`home-manager.users.<user>`), so a user-side change goes
out with the same rebuild. This flake has no `homeConfigurations`, and `nh home switch` fails on it
with "flake does not provide attribute … homeConfigurations".

`os-rebuild`, `os-rebuild-switch`, `os-update`, `os-repair`, `os-clean`, `os-check` wrap those with
`--keep-going`, `--refresh`, `--commit-lock-file` and friends; they are defined in
`home-manager/shell.nix`. `os-update` moves the pinned `omp` release (committing `flake.nix` and
`flake.lock`) before the rebuild, and both it and `os-repair` run `llama-cpp-check` first. `nh clean`
runs daily as a timer.

## What runs

| service | port | reach |
|---|---|---|
| llama.cpp server (Vulkan, presets) | 51536 | LAN — the only thing opened for real |
| `llama-logs`, its log viewer | 51580 | LAN (binds every interface) |
| sshd | 22137 | LAN, keys only, `AllowUsers steelph0enix` |
| CUPS | 631 | loopback |
| avahi | 5353 | not opened, publishing off |

Nothing is port-forwarded on the router, there is no tunnel and no VPN here, and no DNS, search
engine, git host or media server — those are on the framework box. Also running, without a port:
tuned with its PPD profiles, ucodenix, fwupd, LACT, flatpak, docker (with nothing in it), and the
`nh-clean`, `fstrim`, `logrotate`, `fwupd-refresh` timers.

## The model host

`llama-server-vulkan` runs as the `llama` user with
`--host 0.0.0.0 --port 51536 --slots --props --metrics --models-max 1 --models-preset <file> --webui
--perf`, and `GGML_VK_VISIBLE_DEVICES=0` because llvmpipe turns up as a second Vulkan device.

The preset is `/mnt/NVMe/LLMs/llama-server.ini`. **It is not in this repo** — it is edited in place
and needs a unit restart, not a rebuild. Its five model sections are `qwen-27B`, `cyber-tiel-coder`,
`occult-nail`, `lfm` and `sharp-spark`; `--models-max 1` keeps exactly one resident, so a request for
another one pays a reload (the framework box keeps four). Each loaded model gets its own child server
on a loopback port, which is what `--slots` reports through 51536.

Serving is Vulkan only — no ROCm tooling is installed, and the ROCm router everyone associates with
the household is the Docker Compose stack on the framework box.

## Desktop

niri under greetd, with Noctalia v5: the community *Cyberpunk* palette, the dock, DDC/CI
brightness, and `systemd.enable` so the session starts through systemd. wezterm is the terminal
(Noctalia colours, Berkeley Mono, 120x30), swaybg paints a random still per panel through a user
unit that stops after 15 minutes, and `home-manager/theming.nix` propagates the palette to the rest
user session. Hardware-specific pieces: LACT for the 7900 XT, a Coral Edge TPU udev rule, the Moondrop
Dawn Pro 2 audio device owned by the user, low-latency PipeWire (48 kHz, quantum 32) and the full
Bluetooth codec set. `amdgpu` gets `gpu_recovery`, `gfx_off=0`, `runpm=0` on the kernel command line,
and tuned keeps audio power saving off (the `snd-hda-intel.power_save=0` parameter is belt braces).

The session is `niri-session` (login shell, then `niri.service` through systemd), and uwsm is gone
with Hyprland. `home-manager/niri/config.kdl` ends with `include optional=true "noctalia.kdl"`: the
Noctalia palette lands through that file rather than by a theme template appending colours to a
store-owned config. Noctalia provides the lock screen, idle, polkit agent and screenshots, so no
`swaylock`/`swayidle`-style daemon is installed.

## pi

The standalone `pi` agent is configured with the rest of the user config: `home-manager/pi/` holds its
settings, `models.json`, the prompt templates in `prompts/`, and its extensions — five directories, each
documented as a `README.md` for use and an `AGENTS.md` for its internals:

| extension | what it does |
|---|---|
| [`llama-compat`](home-manager/pi/extensions/llama-compat/README.md) | keeps pi's model catalog honest about what a server really serves |
| [`llama-dx`](home-manager/pi/extensions/llama-dx/README.md) | llama.cpp's diagnostics for the current request, in pi's footer |
| [`searxng`](home-manager/pi/extensions/searxng/README.md) | `web_search` against the SearXNG instance on this box |
| [`subagents`](home-manager/pi/extensions/subagents/README.md) | background subagents bound to named models, with concurrency limits |
| [`webfetch`](home-manager/pi/extensions/webfetch/README.md) | `web_fetch` and `web_interact` through a local Chromium |

Pi Roam reads its own live config at `~/.config/pi/server/default/models.json`. The
`home-manager/pi-roam/default.nix` module generates it from the `llama-pc` entry in
`home-manager/pi/models.json`, so the LFM 3 1.7B and LFM 3 VL 2B entries are managed by this repo too.
The framework provider already created in Pi Roam's UI remains app-managed and is not duplicated.
Pi Roam's global prompt is `home-manager/pi-roam/GLOBAL_SYSTEM.md`, installed as
`/home/steelph0enix/.config/pi/AGENTS.md`; it omits the standalone offline and codemode sections.

omp, a pi fork, sits beside it in `home-manager/omp/` and mirrors what the `framework-pc` branch
carries: no pc-local model rows, so it reaches `steelph0enix.framework` only and its subagents queue
on that box's two slots.

Its colours are *generated*: Noctalia's community `pi-agent` template writes
`~/.pi/agent/themes/noctalia.json` from the live palette, which is why no theme file ships here. The
framework branch carries a copy of that generated file so both machines colour pi the same way — when
the palette changes here, that copy is what should be refreshed.

## Outside this repo

| input | path | note |
|---|---|---|
| `llama-cpp` | `~/llama.cpp` | each machine keeps its own checkout, so the two lock files disagree |
| `berkeleyMono` | `~/nixos-nonfree/berkeley-mono` | licensed TTFs, not redistributable |

The `llama-cpp` input is a `path:`, so the working tree *is* the input and there is nothing
to re-pin. Its perf branch is rebased onto `origin/master` by hand; `llama-cpp-check` only fetches
`master` and reports how far the checkout has drifted before a rebuild.

## secrets/

One file on this box: `llama-strix-api-key`, read by `models.json` through
`apiKey: "!cat …/secrets/llama-strix-api-key"` for the ROCm router over on the framework box. A fresh
checkout of this branch needs exactly that one file, mode 0600.
