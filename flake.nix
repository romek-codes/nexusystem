{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    # Update Vesktop independently with: nix flake update nixpkgs-vesktop
    nixpkgs-vesktop.url = "github:NixOS/nixpkgs/nixos-unstable";
    hyprland = {
      url = "github:hyprwm/Hyprland";
    };
    hypr-dynamic-cursors = {
      url = "github:VirtCode/hypr-dynamic-cursors";
      inputs.hyprland.follows = "hyprland";
    };
    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix.url = "github:danth/stylix";
    apple-fonts.url = "github:Lyndeno/apple-fonts.nix";
    sops-nix.url = "github:Mic92/sops-nix";
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixarr.url = "github:rasmus-kirk/nixarr";
    anyrun.url = "github:fufexan/anyrun/launch-prefix";
    textfox.url = "github:adriankarlen/textfox";
    lazygit.url = "github:romek-codes/lazygit/romek/main";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    optmz.url = "github:romek-codes/optmz";
    affinity-nix.url = "github:mrshmllow/affinity-nix";
    pear-desktop-plugins = {
      url = "github:romek-codes/pear-desktop-plugins";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hyprsplit = {
      url = "github:shezdy/hyprsplit";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pineconemc = {
      url = "github:ElyPrismLauncher/Launcher/11.0.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nurpkgs.url = "github:nix-community/NUR";

  };

  outputs =
    inputs@{ nixpkgs, ... }:
    let
      happyRev = "cf91f63ed17d4b6188eddfe5150957f85961ca02";
      happyHash = "sha256-NIblGtoXvfKUj75fysOCwl2yI+GlOTmec6Q0y4vhl3A=";
      sharedModules = [
        {
          nixpkgs = {
            overlays = [
              inputs.affinity-nix.overlays.default
              (final: prev: {
                happy = prev.callPackage ./home/programs/agents/happy.nix {
                  src = prev.fetchFromGitHub {
                    owner = "slopus";
                    repo = "happy";
                    rev = happyRev;
                    hash = happyHash;
                  };
                  version = builtins.substring 0 7 happyRev;
                };
              })
              (final: prev: {
                pineconemc =
                  let
                    pineconePackages =
                      inputs.pineconemc.packages.${prev.stdenv.hostPlatform.system};
                    pineconeUnwrapped =
                      (pineconePackages.prismlauncher-unwrapped.override {
                        extra-cmake-modules = final.kdePackages.extra-cmake-modules;
                      }).overrideAttrs
                        (old: {
                          nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
                            final.pkg-config
                          ];
                        });
                  in
                  pineconePackages.prismlauncher.override {
                    prismlauncher-unwrapped = pineconeUnwrapped;
                  };
              })
              (final: prev: {
                # `rbw edit` corrupts entries that have their own item key ("invalid mac" on every
                # later command). Upstream fix, not merged yet: https://github.com/doy/rbw/pull/368
                # Drop this once a release contains it.
                rbw = prev.rbw.overrideAttrs (old: {
                  patches = (old.patches or [ ]) ++ [ ./nixos/patches/rbw-edit-item-key.patch ];
                });
              })
              (final: prev: {
                openldap = prev.openldap.overrideAttrs (_: {
                  doCheck = false;
                });

                pkgsi686Linux = prev.pkgsi686Linux // {
                  openldap = prev.pkgsi686Linux.openldap.overrideAttrs (_: {
                    doCheck = false;
                  });
                };
              })
            ];
          };
          _module.args = { inherit inputs; };
        }
        inputs.home-manager.nixosModules.home-manager
        inputs.stylix.nixosModules.stylix
        inputs.lanzaboote.nixosModules.lanzaboote
      ];
    in
    {
      nixosConfigurations = {
        lenovo-yoga = nixpkgs.lib.nixosSystem {
          modules = sharedModules ++ [ ./hosts/lenovo-yoga/configuration.nix ];
        };

        meshify = nixpkgs.lib.nixosSystem {
          modules = sharedModules ++ [ ./hosts/meshify/configuration.nix ];
        };

        work = nixpkgs.lib.nixosSystem {
          modules = sharedModules ++ [ ./hosts/work/configuration.nix ];
        };

        iso = nixpkgs.lib.nixosSystem {
          modules = sharedModules ++ [ ./hosts/iso/configuration.nix ];
        };
      };
    };
}
