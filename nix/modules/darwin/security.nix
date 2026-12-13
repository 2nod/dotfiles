{
  config,
  lib,
  user,
  ...
}:
let
  cfg = config.dotfiles.security;
in
{
  options.dotfiles.security.sshHardening = {
    enable = lib.mkEnableOption "public-key-only SSH access for the profile user";
    tailscaleOnly = lib.mkEnableOption "restricting SSH clients to Tailscale address ranges";
  };

  config = lib.mkIf cfg.sshHardening.enable {
    # Remote Login のオン・オフは macOS 側で管理する。
    services.openssh.extraConfig = ''
      PubkeyAuthentication yes
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PermitRootLogin no
      AllowUsers ${user}
    ''
    + lib.optionalString cfg.sshHardening.tailscaleOnly ''
      Match Address *,!100.64.0.0/10,!fd7a:115c:a1e0::/48
        DenyUsers *
      Match all
    '';
  };
}
