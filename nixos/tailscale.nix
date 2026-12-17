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
    # coolify-home advertises its public IP as a route: traffic to it goes through the VPN,
    # so its VPN-only services (Coolify, Immich, Paperless) work by their normal names.
    extraSetFlags = [ "--accept-routes" ];
  };

  # tailscale0 is not trusted: VPN peers (servers, phone) only reach ports the host firewall opens.
  networking.firewall = {
    # required to connect to Tailscale exit nodes
    checkReversePath = "loose";
  };
}
