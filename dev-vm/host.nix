{ self, pkgs, ... }:

{
  imports = [
    ./host-network.nix
    ./host-notify.nix
    ./host-service.nix
    ./host-usb.nix
  ];

  environment.systemPackages = [
    self.packages.${pkgs.stdenv.hostPlatform.system}.dev-vm-enter
    self.packages.${pkgs.stdenv.hostPlatform.system}.dev-vm-list
    self.packages.${pkgs.stdenv.hostPlatform.system}.dev-vm-new-tmp
  ];
}
