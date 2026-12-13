# 常駐エージェント機（agent-host）の台帳（秘密鍵は置かない）
#
# 新しい常駐機（例: darwin-02, omarchy-02）を増設するときはここへ 1 エントリ追加し、
# local.nix で mkDarwinAgentHost / mkOmarchyAgentHost に渡すだけで、
# 全常駐機の authorized_keys と ~/.ssh/config（Host <name>）が自動同期される。
let
  sshKeys = import ./ssh-keys.nix;
in
{
  darwin-01 = {
    os = "darwin";
    system = "aarch64-darwin";
    user = "tsuno";
    tailscaleIp = "100.117.67.8";
    identityFile = "~/.ssh/id_ed25519_darwin_agent";
    publicKey = sshKeys.darwin01Agent;
  };

  omarchy-01 = {
    os = "omarchy";
    system = "x86_64-linux";
    user = "twonod";
    githubUser = "2nod";
    tailscaleIp = "100.93.21.121";
    identityFile = "~/.ssh/id_ed25519_omarchy_agent";
    publicKey = sshKeys.omarchy01Agent;
  };
}
