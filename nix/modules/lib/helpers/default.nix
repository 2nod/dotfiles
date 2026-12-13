{ lib }:
{
  activation = import ./activation.nix { inherit lib; };
  mkUser =
    config: profile:
    import ./user.nix {
      inherit config profile;
    };
}
