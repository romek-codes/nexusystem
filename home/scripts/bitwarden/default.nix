{ pkgs, ... }:
let
  bwVault = import ./bw-vault.nix { inherit pkgs; };

  bitwardenMenu = pkgs.writeShellScriptBin "bitwarden-menu" ''
    export PATH=${bwVault}/bin:${pkgs.bitwarden-cli}/bin:${pkgs.jq}/bin:${pkgs.wtype}/bin:$PATH
    exec ${pkgs.bash}/bin/bash ${./bitwarden-menu.sh} "$@"
  '';
in
{
  home.packages = [
    bwVault
    bitwardenMenu
    pkgs.bitwarden-cli
  ];

  # Locks vaults unused for an hour (BW_VAULT_IDLE_MIN).
  systemd.user.services.bw-vault-lock-idle = {
    Unit.Description = "Lock idle Bitwarden vaults";
    Service = {
      Type = "oneshot";
      ExecStart = "${bwVault}/bin/bw-vault lock-idle";
    };
  };
  systemd.user.timers.bw-vault-lock-idle = {
    Unit.Description = "Lock idle Bitwarden vaults";
    Timer.OnCalendar = "*:0/5";
    Install.WantedBy = [ "timers.target" ];
  };
}
