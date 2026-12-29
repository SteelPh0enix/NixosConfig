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

  # Commits only the named paths, so unrelated staged or dirty files stay untouched.
  commitChanges = message: paths: ''
    if git -C ${repoPath} diff --quiet HEAD -- ${lib.escapeShellArgs paths}; then
      ${info "nothing to commit"}
    else
      git -C ${repoPath} commit -q -m ${lib.escapeShellArg message} -- ${lib.escapeShellArgs paths}
      ${success "committed: ${message}"}
    fi
  '';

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
      commit ? false,
    }:
    let
      finish =
        if commit then
          commitChanges "${input} bump" [
            "flake.nix"
            "flake.lock"
          ]
        else
          ''
            printf '\033[1;32m%s\033[0m\n' "${name}: pinned $latest; commit flake.nix and flake.lock"
          '';
    in
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.git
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
        ${finish}
      '';
    };

  rsyncFlags = "--archive --mkpath --verbose --progress --human-readable";

  pcp = pkgs.writeShellApplication {
    name = "pcp";
    runtimeInputs = [
      pkgs.rsync
      pkgs.coreutils
    ];
    meta.description = "Copy files and directories with an overall progress display";
    text = ''
      usage() {
        cat <<'EOF'
      Usage: pcp [--force] SOURCE... DEST

      Copy SOURCE files and directories to DEST with one live progress line.
      Directories are copied recursively; attributes and symlinks are preserved.

        --force  overwrite existing files without prompting
      EOF
      }

      force=0
      positional=()
      for arg in "$@"; do
        case "$arg" in
          --force)
            force=1
            ;;
          *)
            positional+=("$arg")
            ;;
        esac
      done

      if [ "''${#positional[@]}" -lt 2 ]; then
        usage >&2
        exit 2
      fi

      last=$((''${#positional[@]} - 1))
      dest_arg="''${positional[$last]}"
      sources=("''${positional[@]:0:$last}")

      dest_has_slash=0
      case "$dest_arg" in
        */) dest_has_slash=1 ;;
      esac

      dest="$dest_arg"
      while [ "''${#dest}" -gt 1 ] && [ "''${dest%/}" != "$dest" ]; do
        dest="''${dest%/}"
      done

      # Trailing slashes do not change which source item is copied.
      for i in "''${!sources[@]}"; do
        src="''${sources[$i]}"
        while [ "''${#src}" -gt 1 ] && [ "''${src%/}" != "$src" ]; do
          src="''${src%/}"
        done
        if [ ! -e "$src" ] && [ ! -L "$src" ]; then
          printf "pcp: cannot stat '%s': No such file or directory\n" "$src" >&2
          exit 1
        fi
        sources[i]="$src"
      done

      dest_exists=0
      dest_is_dir=0
      if [ -d "$dest" ]; then
        dest_exists=1
        dest_is_dir=1
      elif [ -e "$dest" ] || [ -L "$dest" ]; then
        dest_exists=1
      fi

      if [ "$dest_exists" -eq 0 ]; then
        if [ "$dest_has_slash" -eq 1 ] || [ "''${#sources[@]}" -gt 1 ]; then
          dest_is_dir=1
        elif [ -d "''${sources[0]}" ] && [ ! -L "''${sources[0]}" ]; then
          dest_is_dir=1
        fi
      fi

      if [ "$dest_exists" -eq 1 ] && [ "$dest_is_dir" -eq 0 ] && [ "$dest_has_slash" -eq 1 ]; then
        printf "pcp: target '%s' is not a directory\n" "$dest_arg" >&2
        exit 1
      fi

      if [ "$dest_is_dir" -eq 0 ]; then
        if [ "''${#sources[@]}" -ne 1 ] || { [ -d "''${sources[0]}" ] && [ ! -L "''${sources[0]}" ]; }; then
          printf "pcp: target '%s' is not a directory\n" "$dest_arg" >&2
          exit 1
        fi
      fi

      # Refuse a directory copy that would write into its own source tree.
      if [ "$dest_is_dir" -eq 1 ]; then
        dest_real=$(realpath -m -- "$dest")
        for src in "''${sources[@]}"; do
          if [ -d "$src" ] && [ ! -L "$src" ]; then
            src_real=$(realpath -m -- "$src")
            if [ "$src_real" = "/" ]; then
              printf "pcp: refusing to copy root directory\n" >&2
              exit 1
            fi
            case "$dest_real" in
              "$src_real" | "$src_real"/*)
                printf "pcp: refusing to copy directory '%s' into itself ('%s')\n" "$src" "$dest_arg" >&2
                exit 1
                ;;
            esac
          fi
        done
      elif [ "$dest_exists" -eq 1 ] && [ "''${sources[0]}" -ef "$dest" ]; then
        printf "pcp: '%s' and '%s' are the same file\n" "''${sources[0]}" "$dest_arg" >&2
        exit 1
      fi

      # Directory sources keep their basename inside a directory target.
      if [ "$dest_is_dir" -eq 1 ]; then
        for src in "''${sources[@]}"; do
          target="$dest/''${src##*/}"
          if [ -e "$target" ] && [ "$src" -ef "$target" ]; then
            printf "pcp: '%s' and '%s' are the same file\n" "$src" "$target" >&2
            exit 1
          fi
        done
        rsync_dest="$dest_arg"
      else
        rsync_dest="$dest"
      fi

      # Count destination files that would be replaced unless --force skips the dry run.
      if [ "$dest_exists" -eq 1 ] && [ "$force" -eq 0 ]; then
        if ! collisions=$(
          rsync \
            --archive \
            --ignore-times \
            --no-inc-recursive \
            --dry-run \
            --itemize-changes \
            -- "''${sources[@]}" "$rsync_dest" |
            awk '/^[>c][fLDS]/ && substr($1, 3, 9) != "+++++++++" { n++ } END { print n + 0 }'
        ); then
          printf 'pcp: preflight failed; nothing was copied\n' >&2
          exit 1
        fi

        if [ "$collisions" -gt 0 ]; then
          if [ ! -t 0 ]; then
            printf "pcp: %s existing file(s) in '%s' will be replaced; aborting without a terminal\n" "$collisions" "$dest_arg" >&2
            exit 1
          fi
          printf "pcp: %s existing file(s) in '%s' will be replaced. Continue? [y/N] " "$collisions" "$dest_arg" >&2
          reply=""
          read -r reply || true
          case "$reply" in
            y | Y) ;;
            *) exit 1 ;;
          esac
        fi
      fi

      exec rsync \
        --archive \
        --info=progress2 \
        --human-readable \
        --ignore-times \
        --no-inc-recursive \
        -- "''${sources[@]}" "$rsync_dest"
    '';
  };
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
          pkgs.git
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

          asset="crucible-v''${version}-linux-x86_64-gfx1151.tar.gz"
          bundle_url=$(printf '%s' "$release" | jq -r --arg asset "$asset" '
            .assets[]
            | select(.name == $asset)
            | .browser_download_url')
          [ -n "$bundle_url" ] || {
            ${error "crucible-update: the newest release has no gfx1151 release bundle"}
            exit 1
          }
          src_url="https://github.com/jaedync/crucible-strix-halo/archive/refs/tags/v''${version}.tar.gz"

          src_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url --unpack "$src_url")")
          bundle_sri=$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url "$bundle_url")")

          sed -i "s|^  version = \"$current\";$|  version = \"$version\";|" "$file"
          sed -i "/^    src = .*fetchFromGitHub {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$src_sri\";|" "$file"
          sed -i "/^    bundle = .*fetchurl {/,/^    };/ s|hash = \"[^\"]*\";|hash = \"$bundle_sri\";|" "$file"

          ${info "crucible-update: overlay rewritten for the newest release bundle"}
          ${commitChanges "crucible bump" [ "nix/overlays/crucible.nix" ]}
          ${success "nix/overlays/crucible.nix rewritten (source and release bundle); rebuild with nh os switch."}
        '';
      };

      piRoamUpdate = pkgs.writeShellApplication {
        name = "pi-roam-update";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.git
          pkgs.gnused
          pkgs.jq
          pkgs.nix
        ];
        meta.description = "Rewrite home-manager/pi-roam/package.nix to the newest Pi Roam build";
        text = ''
          file=${repoPath}/home-manager/pi-roam/package.nix
          manifest=$(curl -fsSL https://dl.earendil.com/pi-roam/stable/manifest.json)
          build=$(printf '%s' "$manifest" | jq -r '.build')
          current=$(sed -n 's/^  build = "\(.*\)";$/\1/p' "$file" | head -n 1)

          if [ "$build" = "$current" ]; then
            printf '\033[1;34m%s\033[0m\n' "pi-roam-update: already at build $build"
            exit 0
          fi

          build_file=$(printf '%s' "$manifest" | jq -r '.pieces["pi-roam"].file')
          build_hash=$(printf '%s' "$manifest" | jq -r '.pieces["pi-roam"].sha256')
          node_file=$(printf '%s' "$manifest" | jq -r '.pieces.node["linux-x64"].file')
          node_hash=$(printf '%s' "$manifest" | jq -r '.pieces.node["linux-x64"].sha256')
          pi_env_file=$(printf '%s' "$manifest" | jq -r '.pieces.piEnv["linux-x64"].file')
          pi_env_hash=$(printf '%s' "$manifest" | jq -r '.pieces.piEnv["linux-x64"].sha256')

          for value in "$build_file" "$node_file" "$pi_env_file"; do
            if [ -z "$value" ] || [ "$value" = null ]; then
              ${error "pi-roam-update: the manifest has no linux-x64 piece"}
              exit 1
            fi
          done

          rewrite_piece() {
            block=$1
            url=$2
            sri=$(nix hash convert --hash-algo sha256 --to sri "$3")
            sed -i "/^  $block = fetchurl {/,/^  };/ s|url = \"[^\"]*\";|url = \"$url\";|" "$file"
            sed -i "/^  $block = fetchurl {/,/^  };/ s|hash = \"[^\"]*\";|hash = \"$sri\";|" "$file"
          }

          rewrite_piece buildTarball "https://dl.earendil.com/pi-roam/stable/files/$build_file" "$build_hash"
          rewrite_piece nodeTarball "https://dl.earendil.com/pi-roam/stable/files/$node_file" "$node_hash"
          rewrite_piece piEnvTarball "https://dl.earendil.com/pi-roam/stable/files/$pi_env_file" "$pi_env_hash"
          sed -i "s|^  build = \"$current\";$|  build = \"$build\";|" "$file"

          printf '\033[1;34m%s\033[0m\n' "pi-roam-update: package rewritten for build $build"
          ${commitChanges "pi-roam bump" [ "home-manager/pi-roam/package.nix" ]}
          ${success "home-manager/pi-roam/package.nix rewritten; rebuild with nh os switch."}
        '';
      };
    in
    [
      dockerHere
      pcp
      llamaCppUpdate
      llamaRocmImageUpdate
      crucibleUpdate
      piRoamUpdate

      (releaseUpdate {
        name = "omp-update";
        repo = "can1357/oh-my-pi";
        input = "omp";
        commit = true;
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
        commit = true;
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
        "Update Crucible, omp, gufo, Pi Roam, llama.cpp and the AdGuard filter lists, rebuild, commit flake.lock"
        ''
          ${info "=== Starting OS Update Sequence ==="}
          ${info "Updating Crucible..."}
          crucible-update
          ${info "Updating omp, gufo and Pi Roam to their newest releases..."}
          omp-update
          gufo-update
          pi-roam-update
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
