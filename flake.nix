{
  description = "NixOS Configuration with Home Manager";

  inputs = {
    # NixOS 26.05 stable channel
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    # Nixpkgs unstable for latest packages
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # ATTENTION: temporary pin for packages that Hydra failed to build in the
    # current nixos-unstable, so they'd compile locally (huge builds):
    #   - codex 0.167.0 (aws-lc-sys; fixed in >= 0.167.1)
    #   - opencode 2.2.5 (not cached; would also compile Node.js), and
    #     opencode-desktop with it (same version, built on opencode)
    #   - tectonic 0.17.0 (not cached; a chatgpt runtime dependency)
    # This older unstable rev has cached, working builds of all of them. Drop
    # each entry from the overlay below once nixos-unstable has it cached again.
    nixpkgs-unstable-pinned.url = "github:NixOS/nixpkgs/55bfb4d7437bd4e09ab7cba58a43bd68eb310044";

    # Home Manager (matching NixOS 26.05)
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative Flatpak management
    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # Encrypted secrets management
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Nix User Repository (used for Firefox addons via rycee.firefox-addons)
    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Personal AI assistant config (Claude Code, Codex CLI, Gemini CLI). The
    # flake exposes a Home-Manager module that symlinks files from a working
    # tree on disk (default ~/.agents) into the assistants' dotfile dirs.
    # nixcfg's wrapper at modules/home-manager/agents.nix imports that module
    # and clones the repo on first activation if the path is missing.
    # Private repo — use SSH so Nix authenticates with the user's key instead
    # of GitHub's unauthenticated HTTPS API (which 404s on private repos).
    agents.url = "git+ssh://git@github.com/samariafar/agents.git";

    # Hermes Agent (Nous Research). Not in nixpkgs; the upstream flake ships
    # the package plus a Home-Manager module, wired up in
    # modules/home-manager/programs/cli/hermes-agent.nix. No
    # `inputs.nixpkgs.follows`: upstream pins its own nixpkgs to select a
    # specific Python and refuses to evaluate against a different one.
    hermes-agent.url = "github:NousResearch/hermes-agent";

    # Nous Research's official Hermes plugins (source only, not a flake).
    # Provides the experimental `claude-subscription-directsdk` model provider
    # that routes Hermes through the logged-in Claude Code CLI (Pro plan).
    hermes-official-plugins = {
      url = "github:NousResearch/hermes-official-plugins";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, nixpkgs-unstable, nixpkgs-unstable-pinned, home-manager, nix-flatpak, sops-nix, nur, ... }@inputs:
    let
      system = "x86_64-linux";

      # Overlay to access unstable packages
      overlays = [
        (final: prev: {
          unstable = import nixpkgs-unstable {
            inherit system;
            config.allowUnfree = true;
            # winboat 0.9.0 still bundles electron_40 (EOL); mirror the
            # whitelist from modules/nixos/system.nix so pkgs.unstable
            # (imported here as a separate pkgset) evaluates too.
            config.permittedInsecurePackages = [
              "electron-40.10.5"
            ];
          };
        })
        # Take broken-in-unstable packages from the pinned rev (see
        # nixpkgs-unstable-pinned input).
        (final: prev:
          let
            pinned = import nixpkgs-unstable-pinned { inherit system; };
          in
          {
            unstable = prev.unstable // {
              inherit (pinned) codex opencode opencode-desktop;
              # chatgpt itself is unfree (never cached) but is only a .deb
              # repack. tectonic comes from the pinned, cached build. codex =
              # null keeps the app's own bundled codex: the pinned 0.162.1 is
              # too old for the app ("Organization settings could not be
              # loaded" — it lacks the application-requirements API), and
              # the matching unstable 0.167.0 doesn't build.
              chatgpt = prev.unstable.chatgpt.override {
                codex = null;
                inherit (pinned) tectonic-unwrapped;
              };
            };
          })
        nur.overlays.default
        (import ./overlays/claudebar.nix)
        (import ./overlays/claude-desktop.nix)
        (import ./overlays/herdr-desktop.nix)
        #(import ./overlays/duplicati-gui.nix)  # Duplicati disabled — see modules/nixos/backup.nix
      ];
    in
    {
      nixosConfigurations = {
        # Workstation configuration
        # Usage: nixos-rebuild switch --sudo --flake ~/.nixcfg#workstation
        workstation = nixpkgs.lib.nixosSystem {
          inherit system;

          specialArgs = {
            inherit inputs;
            inherit (inputs) nixpkgs-unstable;
          };

          modules = [
            # Apply overlays
            { nixpkgs.overlays = overlays; }

            # Main configuration
            ./hosts/workstation/configuration.nix

            # Flatpak (declarative)
            nix-flatpak.nixosModules.nix-flatpak

            # Encrypted secrets
            sops-nix.nixosModules.sops

            # NUR module (exposes pkgs.nur.repos.*)
            nur.modules.nixos.default

            # Home Manager
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              # Rename pre-existing files that home-manager wants to manage
              # (e.g. ~/.config/user-dirs.dirs created by GNOME on first boot)
              # rather than aborting with "would be clobbered".
              home-manager.backupFileExtension = "hm-bak";
              home-manager.extraSpecialArgs = {
                inherit inputs;
                inherit (inputs) nixpkgs-unstable;
              };
              home-manager.users.sam = import ./users/sam/home.nix;
            }
          ];
        };
      };
    };
}
