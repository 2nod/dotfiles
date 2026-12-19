{ ... }:
{
  # Keep the addon directory itself writable so Anki can manage meta.json and __pycache__.
  xdg.dataFile = {
    "Anki2/addons21/tutor_atsu_sync/manifest.json".source = ./addon/manifest.json;
    "Anki2/addons21/tutor_atsu_sync/core.py".source = ./addon/core.py;
    "Anki2/addons21/tutor_atsu_sync/__init__.py".source = ./addon/__init__.py;
  };
}
