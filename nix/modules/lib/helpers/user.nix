{
  config,
  profile ? { },
}:
let
  username = profile.githubUser or config.home.username;
  githubId = "42732270";
  email = "${githubId}+${username}@users.noreply.github.com";
in
{
  inherit username githubId email;
}
