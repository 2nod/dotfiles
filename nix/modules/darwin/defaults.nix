{ ... }:
{
  # macOS defaults (based on ryoppippi/dotfiles)
  system.defaults = {
    dock = {
      autohide = true; # Auto-hide Dock to save screen space.
      tilesize = 45; # Dock icon size.
      "persistent-apps" = [ ]; # Remove pinned apps.
      "show-recents" = false; # Hide recent apps in Dock.
      mineffect = "genie"; # Minimize animation style.
      orientation = "bottom"; # Dock position.
    };

    finder = {
      AppleShowAllExtensions = true; # Always show file extensions.
      AppleShowAllFiles = true; # Show hidden files.
      ShowPathbar = true; # Show path bar.
      ShowStatusBar = true; # Show status bar.
      FXEnableExtensionChangeWarning = false; # Disable extension change warning.
      FXPreferredViewStyle = "Nlsv"; # Default to list view.
    };

    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark"; # Use Dark Mode.
      ApplePressAndHoldEnabled = false; # Disable accent popup on key hold.
      AppleShowAllExtensions = true; # Also set at global domain.
      KeyRepeat = 2; # Faster key repeat.
      InitialKeyRepeat = 25; # Shorter delay before repeating.
      "com.apple.trackpad.scaling" = 1.3; # Trackpad speed.
      NSAutomaticCapitalizationEnabled = false; # Disable auto-capitalization.
      NSAutomaticDashSubstitutionEnabled = false; # Disable smart dashes.
      NSAutomaticPeriodSubstitutionEnabled = false; # Disable double-space period.
      NSAutomaticQuoteSubstitutionEnabled = false; # Disable smart quotes.
      NSAutomaticSpellingCorrectionEnabled = false; # Disable auto-correct.
      # メニューバーのアイコン間隔。macOS 既定・8・4 と広げて試したが、どれも
      # 間延びして見えたため 2 に戻した。Ice で畳むようになった後も好みは変わらず。
      NSStatusItemSpacing = 2; # Menu bar spacing.
      NSStatusItemSelectionPadding = 2; # Menu bar item padding.
    };

    screencapture = {
      location = "~/Pictures/Screenshots"; # Screenshot save location.
      type = "png"; # Screenshot file format.
    };

    trackpad = {
      Clicking = false; # Disable tap-to-click.
      TrackpadRightClick = true; # Enable two-finger right click.
      TrackpadThreeFingerDrag = false; # Disable three-finger drag.
    };

    CustomUserPreferences = {
      # Activity Monitor can garble localized virtual machine service names in
      # Japanese environments, so prefer English just for that app.
      "com.apple.ActivityMonitor" = {
        AppleLanguages = [ "en" ];
      };

      # Spotlight / Mission Control / Spaces shortcuts
      "com.apple.symbolichotkeys" = {
        AppleSymbolicHotKeys = {
          # Spotlight (Cmd + Space)
          "64".enabled = false;
          # Mission Control (Ctrl + Up)
          "32" = {
            enabled = true;
            value = {
              type = "standard";
              parameters = [
                65535
                126
                2359296
              ];
            };
          };
          # Application windows (Ctrl + Down)
          "33" = {
            enabled = true;
            value = {
              type = "standard";
              parameters = [
                65535
                125
                2359296
              ];
            };
          };
          # Move left a Space (Ctrl + Left)
          "79" = {
            enabled = true;
            value = {
              type = "standard";
              parameters = [
                65535
                123
                2359296
              ];
            };
          };
          # Move right a Space (Ctrl + Right)
          "81" = {
            enabled = true;
            value = {
              type = "standard";
              parameters = [
                65535
                124
                2359296
              ];
            };
          };
        };
      };
      # Detailed trackpad settings not covered by system.defaults.trackpad.
      "com.apple.AppleMultitouchTrackpad" = {
        FirstClickThreshold = 0; # Light click.
        SecondClickThreshold = 0; # Light force click.
        ActuateDetents = 1; # Enable haptic feedback.
        ForceSuppressed = 0; # Allow force click.
        TrackpadThreeFingerTapGesture = 0; # Disable lookup gesture.
      };
      # Same tuning for Bluetooth trackpad.
      "com.apple.driver.AppleBluetoothMultitouch.trackpad" = {
        FirstClickThreshold = 0;
        SecondClickThreshold = 0;
        ActuateDetents = 1;
        ForceSuppressed = 0;
      };
    };
  };
}
