# Discord is a popular chat application.
{ inputs, pkgs, ... }: {
  #imports = [ inputs.nixcord.homeModules.nixcord ];

  # nixcord dont wanna work
  programs.vesktop = {
    enable = true;
    package = inputs.nixpkgs-vesktop.legacyPackages.${pkgs.stdenv.hostPlatform.system}.vesktop;
    #config = { frameless = true; };
  };
}
