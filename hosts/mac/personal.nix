# hosts/mac/personal.nix — computer-3, the personal Apple Silicon Mac.
#
# Layers the personal-only apps on top of hosts/mac/common.nix. Homebrew's
# tap/brew/cask options are lists, so everything here is appended to the
# shared set rather than replacing it.
#
# `onActivation.cleanup` stays at the common default of "zap": on a machine
# where nothing gets installed out-of-band, having brew reap anything not
# declared here is the point.
{ username, ... }:

let
  # Battery % at or below which lid-closed awake mode switches itself off
  # (on battery only). See the lid-awake section below.
  lidAwakeMinBattery = 20;
  lidAwakeForceFile = "/Users/${username}/.local/state/lid-awake/force";
in
{
  homebrew = {
    taps = [
      "frankea/whisky"
    ];
    casks = [
      # jetbrains-toolbox is personal-only: its license
      # distinguishes personal from commercial use, so it stays off the work Mac.
      "jetbrains-toolbox"
      # Android SDK for Flutter (bayesian transit app). ANDROID_HOME points at
      # its root in users/jackw/home-darwin.nix; SDK packages come from sdkmanager.
      "android-commandlinetools"
      # gaming / compatibility layers
      "playcover-community"
      # Wine wrapper for Windows games: the maintained community fork
      # (github.com/frankea/Whisky). The bare `whisky` cask is the archived
      # upstream build, so this has to be fully qualified.
      "frankea/whisky/whisky"
      "steam"
      "minecraft"
      # messaging apps
      "signal"
      # menu bar — runs the lid-awake toggle below
      "swiftbar"
      # tailnet client; signs in as a user device (see ~/work/machines/tailscale)
      "tailscale-app"
      # Cloudflare WARP (1.1.1.1 VPN client)
      "cloudflare-warp"
    ];
  };

  # Menu-bar toggle for staying awake with the lid closed.
  #
  # `pmset disablesleep` is the only thing that survives a lid close without
  # an external display, and it needs root, so sudoers allows exactly the two
  # toggle commands without a password. SwiftBar runs the plugin below; the
  # 10s in its filename is the refresh interval, so the icon also catches
  # changes made from a terminal. The low-battery cutoff is a separate root
  # daemon rather than part of the plugin, so it still fires if SwiftBar is
  # quit or crashes.
  #
  # "Force on" mode skips that cutoff: the plugin creates lidAwakeForceFile
  # and the daemon leaves sleep disabled while it exists. The flag is
  # cleared whenever awake mode turns off (from the menu, or noticed on the
  # plugin's next refresh), so force never carries over to the next session.

  security.sudo.extraConfig = ''
    ${username} ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
  '';

  launchd.daemons.lid-awake-low-battery = {
    script = ''
      /usr/bin/pmset -g | /usr/bin/grep -Eq 'SleepDisabled[[:space:]]+1' || exit 0
      [ -e "${lidAwakeForceFile}" ] && exit 0
      batt=$(/usr/bin/pmset -g batt)
      echo "$batt" | /usr/bin/grep -q "Battery Power" || exit 0
      pct=$(echo "$batt" | /usr/bin/grep -Eo '[0-9]+%' | /usr/bin/head -1 | /usr/bin/tr -d %)
      [ -n "$pct" ] && [ "$pct" -le ${toString lidAwakeMinBattery} ] || exit 0
      /usr/bin/pmset -a disablesleep 0
      if /usr/sbin/ioreg -r -k AppleClamshellState -d 4 \
          | /usr/bin/grep -q '"AppleClamshellState" = Yes'; then
        /usr/bin/pmset sleepnow
      fi
    '';
    serviceConfig = {
      RunAtLoad = true;
      StartInterval = 30;
    };
  };

  # With sleep disabled, closing the lid doesn't take the normal clamshell
  # path, so the internal panel can stay lit (and anything holding a display
  # assertion, like `caffeinate -d`, keeps it that way). While awake mode is
  # on and the lid is shut, keep forcing the display to sleep. Re-running it
  # every few seconds is harmless when it's already off, and it catches a
  # wake caused by an assertion or a stray HID event.
  #
  # `displaysleepnow` blanks every display, so it skips when an external
  # monitor is attached (lid-closed desk use). system_profiler is the slow
  # check (~0.75s), so it only runs once the two cheap checks have passed:
  # any display without "Connection Type: Internal" counts as external.
  launchd.daemons.lid-awake-display-off = {
    script = ''
      /usr/bin/pmset -g | /usr/bin/grep -Eq 'SleepDisabled[[:space:]]+1' || exit 0
      /usr/sbin/ioreg -r -k AppleClamshellState -d 4 \
        | /usr/bin/grep -q '"AppleClamshellState" = Yes' || exit 0
      displays=$(/usr/sbin/system_profiler SPDisplaysDataType)
      total=$(echo "$displays" | /usr/bin/grep -c 'Resolution:')
      internal=$(echo "$displays" | /usr/bin/grep -c 'Connection Type: Internal')
      [ "$total" -gt "$internal" ] && exit 0
      /usr/bin/pmset displaysleepnow
    '';
    serviceConfig = {
      RunAtLoad = true;
      StartInterval = 5;
    };
  };

  system.defaults.CustomUserPreferences."com.ameba.SwiftBar" = {
    PluginDirectory = "/Users/${username}/.config/swiftbar";
  };

  home-manager.users.${username}.home.file.".config/swiftbar/lid-awake.10s.sh" = {
    executable = true;
    text = ''
      #!/bin/bash
      # <swiftbar.hideAbout>true</swiftbar.hideAbout>
      # <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
      # <swiftbar.hideLastUpdated>true</swiftbar.hideLastUpdated>
      # <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
      # <swiftbar.hideSwiftBar>true</swiftbar.hideSwiftBar>
      on=$(/usr/bin/pmset -g | /usr/bin/awk '/SleepDisabled/ { print $2 }')
      force="${lidAwakeForceFile}"
      pmset_set() { /usr/bin/sudo -n /usr/bin/pmset -a disablesleep "$1"; }
      case "$1" in
        on)      /bin/rm -f "$force"; pmset_set 1; exit ;;
        force)   /bin/mkdir -p "''${force%/*}" && /usr/bin/touch "$force"; pmset_set 1; exit ;;
        unforce) /bin/rm -f "$force"; exit ;;
        off)     /bin/rm -f "$force"; pmset_set 0; exit ;;
      esac
      # Turned off elsewhere (terminal, low-battery daemon): drop a stale flag.
      [ "$on" = 1 ] || /bin/rm -f "$force"
      if [ "$on" = 1 ] && [ -e "$force" ]; then
        echo ":cup.and.saucer.fill: | sfcolor=orange"
        echo "---"
        echo "Awake with lid closed: Forced on"
        echo "Ignores battery level, stays on until turned off | size=11"
        echo "Use ${toString lidAwakeMinBattery}% battery cutoff | bash='$0' param1=unforce terminal=false refresh=true"
        echo "Turn off | bash='$0' param1=off terminal=false refresh=true"
      elif [ "$on" = 1 ]; then
        echo ":cup.and.saucer.fill:"
        echo "---"
        echo "Awake with lid closed: On"
        echo "Turns off at ${toString lidAwakeMinBattery}% on battery | size=11"
        echo "Force on (ignore battery) | bash='$0' param1=force terminal=false refresh=true"
        echo "Turn off | bash='$0' param1=off terminal=false refresh=true"
      else
        echo ":moon.zzz:"
        echo "---"
        echo "Awake with lid closed: Off"
        echo "Turn on | bash='$0' param1=on terminal=false refresh=true"
        echo "Force on (ignore battery) | bash='$0' param1=force terminal=false refresh=true"
      fi
    '';
  };

  launchd.user.agents.swiftbar.serviceConfig = {
    ProgramArguments = [ "/Applications/SwiftBar.app/Contents/MacOS/SwiftBar" ];
    RunAtLoad = true;
    ProcessType = "Interactive";
  };

  # Bayesian transit app: pull finished feed recordings from the recorder on
  # the Hetzner server every 15 minutes (and at login/wake), then delete them
  # there once verified. Repo: ~/Documents/bayesian transit app
  # (backend/deploy/hetzner). Not nix-built: the binary comes from
  # `backend/scripts/install-rtsync.sh` into ~/.local/bin, and the token
  # lives in ~/.config/bayesian-transit/sync-token. Nix leaves both alone.
  # Data goes to ~/bayesian-transit-data: macOS blocks background jobs from
  # ~/Documents.
  launchd.user.agents.bayesian-transit-rtsync.serviceConfig = {
    ProgramArguments = [
      "/Users/${username}/.local/bin/bayesian-transit-rtsync"
      "-url" "https://recorder.159-69-27-31.sslip.io"
      "-dest" "/Users/${username}/bayesian-transit-data"
      "-token-file" "/Users/${username}/.config/bayesian-transit/sync-token"
    ];
    StartInterval = 900;
    RunAtLoad = true;
    ProcessType = "Background";
    LowPriorityIO = true;
    StandardOutPath = "/Users/${username}/Library/Logs/bayesian-transit-rtsync.log";
    StandardErrorPath = "/Users/${username}/Library/Logs/bayesian-transit-rtsync.log";
  };
}
