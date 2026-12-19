{ config, ... }: {
  imports =
    [ ./variables.nix ../../nixos/shared.nix ../../nixos/tailscale.nix ./hardware-configuration.nix ];

  home-manager.users."${config.var.username}" = import ./home.nix;

  # Keep local builds responsive, including memory-heavy Rust builds.
  nix.settings.max-jobs = 1;
  nix.settings.cores = 2;

  services.udev.extraRules = ''
    # OBS virtual camera
    KERNEL=="video[0-9]*", GROUP="video", MODE="0666"

    # Logitech devices for Solaar
    SUBSYSTEM=="usb", ATTRS{idVendor}=="046d", MODE="0666"
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="046d", MODE="0666"
  '';

  # SSH for the work PC, reachable only over the VPN (tailscale0), key only.
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];
  users.users."${config.var.username}".openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKZ3zIWs8jcySJKAoEg3Zif8vP8O9CCwv6x1xxFtD7qH work-pc"
  ];

  # Don't touch this
  system.stateVersion = "24.05";
}
