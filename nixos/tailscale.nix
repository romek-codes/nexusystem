# Tailscale is a VPN service that makes it easy to connect your devices between each other.
{ config, ... }: {
  security.sudo.extraRules = [{
    users = [ config.var.username ];
    commands = [
      {
        command = "/etc/profiles/per-user/${config.var.username}/bin/tailscale";
        options = [ "NOPASSWD" ];
      }
      {
        command = "/run/current-system/sw/bin/tailscale";
        options = [ "NOPASSWD" ];
      }
    ];
  }];
  services.tailscale = {
    enable = true;
    openFirewall = true;
  };

  # tailscale0 is not trusted: VPN peers (servers, phone) only reach ports the host firewall opens.
  networking.firewall = {
    # required to connect to Tailscale exit nodes
    checkReversePath = "loose";
  };
}
