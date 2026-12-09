{
  pkgs,
  lib,
  settings,
  ...
}:
let
  inherit (settings)
    repoPath
    llamaCppPath
    llmEngineUnits
    defaultLlmEngine
    ;

  allLlmUnits = lib.concatLists (lib.attrValues llmEngineUnits);

  # ANSI status lines via printf, so any shell renders them.
  say = sgr: message: ''printf '\033[1;${sgr}m%s\033[0m\n' ${lib.escapeShellArg message}'';
  error = say "31";
  warning = say "38;5;208"; # orange
  info = say "34";
  success = say "32";

  # POSIX-sh so the scripts also work from `nvim :!`, systemd-run and non-interactive ssh.
  script =
    name: description: text:
    pkgs.writeShellApplication {
      inherit name text;
      runtimeInputs = [
        pkgs.nh
        pkgs.git
        pkgs.nix
      ];
      meta.description = description;
    };

  # Moves a flake input pinned to a release tag (`github:<repo>/v1.2.3`) to the newest GitHub
  # release and re-locks just that input. The lock carries the hashes.
  releaseUpdate =
    {
      name,
      repo,
      input,
      post ? "",
    }:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.gnused
        pkgs.jq
        pkgs.nix
      ];
      meta.description = "Move the ${input} flake input to the newest ${repo} release";
      text = ''
        cd ${repoPath}

        latest=$(curl -fsSL https://api.github.com/repos/${repo}/releases/latest | jq -r '.tag_name')
        current=$(sed -n -E 's|.*github:${repo}/(v[0-9.]+)".*|\1|p' flake.nix | head -n 1)

        case "$latest" in
          v[0-9]*) ;;
          *)
            ${error "${name}: the newest ${repo} release has no version tag"}
            exit 1
            ;;
        esac
        if [ "$latest" = "$current" ]; then
          printf '\033[1;34m%s\033[0m\n' "${name}: already at $latest"
          exit 0
        fi

        printf '\033[1;34m%s\033[0m\n' "${name}: moving $current -> $latest"
        ${post}
        sed -i -E "s|github:${repo}/v[0-9.]+|github:${repo}/$latest|" flake.nix
        nix flake update ${input}
        printf '\033[1;32m%s\033[0m\n' "${name}: pinned $latest; commit flake.nix and flake.lock"
      '';
    };

  rsyncFlags = "--archive --mkpath --verbose --progress --human-readable";
in
{
  # This option is what makes `home.shellAliases` reach fish.
  programs.fish.enable = true;

  # ~/.npm/bin: programs.npm sets the prefix but never adds its bin to PATH.
  home.sessionPath = [ "$HOME/.npm/bin" ];

  home.sessionVariables = {
    LLAMA_CPP_REPO_PATH = llamaCppPath;
    LLAMA_CPP_VENV_PATH = "${llamaCppPath}/.venv";
  };

  # eza's integration already provides ls/ll/la/lt/lla, so only `l` is added, through `ls`.
  home.shellAliases = {
    l = "ls -lh";
    e = "$EDITOR";
    eh = "$EDITOR .";
    cpr = "cp -r";
    rbt = "sudo systemctl reboot";
    cfge = "$EDITOR ${repoPath}";
    jrn = "sudo journalctl -u";
    sts = "sudo systemctl status";
    str = "sudo systemctl restart";
    rcp = "rsync ${rsyncFlags}";
    rcpc = "rsync ${rsyncFlags} --compress";
  };

  programs.fish.functions = {
    # Sourcing activate.fish only works in fish, so this one stays a fish function - every
    # script below uses $LLAMA_CPP_VENV_PATH/bin directly instead.
    llama-cpp-venv-activate = {
      description = "Activate the llama.cpp venv";
      body = ''
        ${info "Activating llama.cpp venv..."}
        source "$LLAMA_CPP_VENV_PATH/bin/activate.fish"
      '';
    };
  };

  home.packages =
    let
      dockerHere = pkgs.writeShellApplication {
        name = "docker-here";
        runtimeInputs = [ pkgs.docker ];
        meta.description = "Run a container with $PWD mounted at the same path";
        text = ''
          usage() {
            cat <<'EOF'
          docker-here - run a container against the current directory

          Usage: docker-here [OPTIONS] IMAGE [ARG...]

            -s, --shell   interactive run (-it), image command defaults to the image's shell
            -g, --gpu     pass through the AMD GPU nodes and disable the seccomp profile
            -h, --help    show this help

          $PWD is mounted at the same path inside the container and used as the workdir.

          Examples:
            docker-here alpine ls -l
            docker-here --shell python:3.14
            docker-here --shell --gpu ollama/ollama
          EOF
          }

          tty=( )
          gpu=( )

          while [ "$#" -gt 0 ]; do
            case "$1" in
              -s | --shell) tty=( -it ) ;;
              -g | --gpu) gpu=( --device /dev/kfd --device /dev/dri --security-opt seccomp=unconfined ) ;;
              -h | --help) usage; exit 0 ;;
              --) shift; break ;;
              -*)
                printf 'docker-here: unknown option: %s\n' "$1" >&2
                usage >&2
                exit 2
                ;;
              *) break ;;
            esac
            shift
          done

          if [ "$#" -eq 0 ]; then
            usage >&2
            exit 2
          fi

          # No `-u $(id -u)`: on rootless docker container root is already our host uid; forcing
          # it maps to an unmapped subuid and $PWD turns unwritable.
          exec docker run --rm "''${tty[@]}" "''${gpu[@]}" -v "$PWD:$PWD" -w "$PWD" "$@"
        '';
      };

      llamaCppUpdate = script "llama-cpp-update" "Pull the latest llama.cpp checkout" ''
        dir="''${LLAMA_CPP_REPO_PATH:-${llamaCppPath}}"
        if [ ! -d "$dir/.git" ]; then
          ${error "No llama.cpp checkout found"}
          exit 1
        fi
        if ! git -C "$dir" diff --quiet; then
          ${warning "Uncommitted changes in the llama.cpp checkout - the pull may conflict."}
        fi
        ${info "Pulling llama.cpp updates..."}
        git -C "$dir" pull
        ${success "llama.cpp updated."}
      '';

      llamaRocmImageUpdate = pkgs.writeShellApplication {
        name = "llama-rocm-image-update";
        runtimeInputs = [
          pkgs.docker
          pkgs.git
        ];
        meta.description = "Rebuild the ROCm llama.cpp image and load it into the llm account's rootless Docker daemon";
        text = ''
          repo=${settings.llamaRocmToolboxesPath}
          image=${settings.llamaRocmImage}

          if [ ! -d "$repo/.git" ]; then
            ${info "Cloning amd-strix-halo-toolboxes..."}
            git clone https://github.com/kyuz0/amd-strix-halo-toolboxes.git "$repo"
          fi
          if ! git -C "$repo" diff --quiet; then
            ${warning "Uncommitted changes in the toolboxes checkout - the pull may conflict."}
          fi
          ${info "Pulling amd-strix-halo-toolboxes..."}
          git -C "$repo" pull --ff-only

          # --no-cache is the refresh mechanism: the Dockerfile clones at branch HEAD.
          ${info "Building the llama.cpp ROCm (gfx1151) image..."}
          ( cd "$repo/toolboxes" && docker build --no-cache -t "$image" -f Dockerfile.rocm-10.1-strix-llama . )

          # The container runs on llm's daemon, which cannot see the caller's storage.
          ${info "Loading the image into llm's rootless daemon..."}
          docker save "$image:latest" \
            | sudo env DOCKER_HOST="unix:///run/user/$(id -u llm)/docker.sock" ${pkgs.docker}/bin/docker load

          ${success "Done. Restart llama-server-rocm if it is running to use the new image."}
        '';
      };
      crucibleUpdate = pkgs.writeShellApplication {
        name = "crucible-update";
        runtimeInputs = [
          pkgs.curl
          pkgs.jq
          pkgs.nix
          pkgs.gnused
          pkgs.coreutils
        ];
        meta.description = "Rewrite nix/overlays/crucible.nix to the newest Crucible release";
        text = ''
          file=${repoPath}/nix/overlays/crucible.nix

          release=$(curl -fsSL https://api.github.com/repos/jaedync/crucible-strix-halo/releases/latest)
          version=$(printf '%s' "$release" | jq -r '.tag_name' | sed 's/^v//')
          current=$(sed -n 's/^  version = "\(.*\)";$/\1/p' "$file" | head -n 1)

          if [ "$version" = "$current" ]; then
            ${info "crucible-update: already at the release the overlay pins"}
            exit 0
          fi

          server_url=$(printf '%s' "$release" | jq -r '
            .assets[]
            | select((.name | startswith("crucible-v")) and (.name | endswith(".gz")))
            | .browser_download_url' | head -n 1)
          flashnext_url=$(printf '%s' "$release" | jq -r '
            .assets[]
            | select((.name | startswith("libcrucible_flashnext-")) and (.name | endswith(".so.gz")))
            | .browser_download_url' | head -n 1)
          qwen4_url=$(printf '%s' "$release" | jq -r '
            .assets[]
            | select((.name | startswith("libcrucible_qwen4-")) and (.name | endswith(".so.gz")))
            | .browser_download_url' | head -n 1)
          [ -n "$server_url" ] || {
            ${error "crucible-update: the newest release has no crucible-v*-linux-x86_64 asset"}
            exit 1
          }
          [ -n "$flashnext_url" ] || {
            ${error "crucible-update: the newest release has no gfx1151 flashnext plugin asset"}
            exit 1
          }
          [ -n "$qwen4_url" ] || {
            ${error "crucible-update: the newest release has no gfx1151 qwen4 plugin asset"}
            exit 1
          }
          src_url="https://github.com/jaedync/crucible-strix-halo/archive/refs/tags/v''${version}.tar.gz"

          src_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url --unpack "$src_url")")
          server_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url "$server_url")")
          flashnext_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url "$flashnext_url")")
          qwen4_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url "$qwen4_url")")

          sed -i "s|^  version = \"$current\";$|  version = \"$version\";|" "$file"
          sed -i "/^    src = .*fetchFromGitHub {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$src_sri\";|" "$file"
          sed -i "/^    server = .*fetchurl {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$server_sri\";|" "$file"
          sed -i "/^    flashnextPlugin = .*fetchurl {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$flashnext_sri\";|" "$file"
          sed -i "/^    qwen4Plugin = .*fetchurl {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$qwen4_sri\";|" "$file"

          ${info "crucible-update: overlay rewritten for the newest release, server and both plugins included"}
          ${success "nix/overlays/crucible.nix rewritten (source, server, Flash-Next plugin, Qwen4 plugin); rebuild with nh os switch and commit the file."}
        '';
      };
    in
    [
      dockerHere
      llamaCppUpdate
      llamaRocmImageUpdate
      crucibleUpdate

      (releaseUpdate {
        name = "omp-update";
        repo = "can1357/oh-my-pi";
        input = "omp";
        # The tag carries its own rust-overlay for its `rust-toolchain.toml`; a newer tag with the
        # old overlay has no binary cache for the toolchain.
        post = ''
          overlay=$(curl -fsSL "https://raw.githubusercontent.com/can1357/oh-my-pi/$latest/flake.lock" |
            jq -r '.nodes["rust-overlay"].locked.rev')
          if [ "''${#overlay}" -ne 40 ]; then
            ${error "omp-update: the release flake.lock has no rust-overlay revision"}
            exit 1
          fi
          sed -i -E "s|github:oxalica/rust-overlay/[0-9a-f]{40}|github:oxalica/rust-overlay/$overlay|" flake.nix
        '';
      })

      (releaseUpdate {
        name = "gufo-update";
        repo = "gufo-org/gufo";
        input = "gufo";
      })

      (script "os-rebuild" "Build the NixOS system configuration" ''
        ${info "Rebuilding NixOS..."}
        nh os boot --keep-going
        ${success "System rebuild complete."}
      '')

      (script "os-rebuild-switch" "Build and switch to a new NixOS system configuration" ''
        ${info "Rebuilding NixOS and switching to the new build..."}
        nh os switch --keep-going
        ${success "System rebuild complete, switched to new build."}
      '')

      # Restarting AdGuard refreshes the filter lists: the preStart merge replaces the top-level
      # `filters`, wiping the `last_updated` stamps it would otherwise honour.
      (script "os-update"
        "Update Crucible, omp, gufo, llama.cpp and the AdGuard filter lists, rebuild, commit flake.lock"
        ''
          ${info "=== Starting OS Update Sequence ==="}
          ${info "Updating Crucible..."}
          crucible-update
          ${info "Updating omp and gufo to their newest releases..."}
          omp-update
          gufo-update
          llama-cpp-update

          ${info "Refreshing AdGuard Home filter lists..."}
          sudo systemctl restart adguardhome
          # grace period for DNS restart
          sleep 5
          ${info "Rebuilding NixOS with updated inputs..."}
          nh os boot --keep-going --show-trace --refresh --commit-lock-file --update
          ${success "=== OS Update done! ==="}
        ''
      )

      (script "os-clean" "Garbage-collect the Nix store and prune gcroots" ''
        ${info "Running NixOS cleanup..."}
        nh clean all
        ${success "System clean complete."}
      '')

      # `nix store verify` has no --repair yet, so this one stays on the old CLI.
      (script "os-check" "Verify and repair the Nix store" ''
        ${info "Running NixOS store check/fix..."}
        sudo nix-store --verify --check-contents --repair
        ${success "NixOS store check/fix complete!"}
      '')

      (script "os-repair" "Rebuild the whole OS, repair nix store and install bootloader." ''
        ${info "=== Starting OS Update Sequence ==="}
        llama-cpp-update
        ${info "Rebuilding NixOS with updated inputs..."}
        nh os boot --keep-going --repair --show-trace --install-bootloader
        ${success "=== OS Update done! ==="}
      '')

      # The engines conflict with each other pairwise, so one transaction stopping them all is a
      # cyclic one; each unit gets its own transaction instead.
      (script "stop-llm" "Stop all LLM engines" ''
        ${info "Stopping all LLM engines..."}
        status=0
        for unit in ${lib.escapeShellArgs allLlmUnits}; do
          sudo systemctl stop "$unit" || status=1
        done
        [ "$status" -eq 0 ] && ${success "Stopped!"}
        exit "$status"
      '')

      (script "start-llm" "Start the default LLM engine" ''
        ${info "Starting the default LLM engine (${defaultLlmEngine})..."}
        sudo systemctl start ${lib.escapeShellArgs llmEngineUnits.${defaultLlmEngine}}
        ${success "Started!"}
      '')

      # ROCm venv for the conversion scripts.
      (pkgs.writeShellApplication {
        name = "llama-cpp-venv-create";
        runtimeInputs = [ pkgs.uv ];
        meta.description = "Create the llama.cpp ROCm venv (torch with the rocm backend)";
        text = ''
          venv="''${LLAMA_CPP_VENV_PATH:-${llamaCppPath}/.venv}"
          printf '\033[1;34mCreating venv in %s...\033[0m\n' "$venv"
          uv venv -c -p 3.14 --color auto --no-config "$venv"

          ${info "Installing/updating packages..."}
          VIRTUAL_ENV="$venv" uv pip install --upgrade pip wheel setuptools transformers numpy torch sentencepiece \
              --prerelease=allow \
              --index-strategy unsafe-best-match \
              --torch-backend=rocm7.2

          VIRTUAL_ENV="$venv" uv pip install --upgrade "${llamaCppPath}/gguf-py"
          ${success "Done! Activate it with 'llama-cpp-venv-activate' (fish)."}
        '';
      })

      (pkgs.writeShellApplication {
        name = "llama-cpp-hf-to-gguf";
        meta.description = "Convert a HuggingFace model to GGUF: llama-cpp-hf-to-gguf <out.gguf> <model_dir_or_repo>";
        text = ''
          if [ "$#" -ne 2 ]; then
            printf 'usage: llama-cpp-hf-to-gguf <out.gguf> <model_dir_or_repo>\n' >&2
            exit 2
          fi
          exec "''${LLAMA_CPP_VENV_PATH:-${llamaCppPath}/.venv}"/bin/python \
            "''${LLAMA_CPP_REPO_PATH:-${llamaCppPath}}"/convert_hf_to_gguf.py \
            --outfile "$1" --outtype auto "$2"
        '';
      })
    ];
}
