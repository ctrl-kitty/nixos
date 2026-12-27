{
  config,
  flakeHost,
  inputs,
  lib,
  pkgs,
  ...
}:
# nix shell nixpkgs#jq nixpkgs#colordiff -c bash -c "colordiff -u --nobanner <(jq -S . ~/.config/noctalia/settings.json) <(noctalia-shell ipc call state all | jq -S .settings)"
{
  stylix.targets.noctalia.enable = false;
  programs.noctalia = {
    enable = true;
    systemd.enable = true;
    package = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./clipboard-single-click-paste.patch ./network-card.patch ];
    });

    settings = {
      plugins = {
        # Format: "<source>/<plugin-id>"
        enabled = [
          "local/private-link"
        ];
      };
      audio = {
        enable_overdrive = true;
      };

      bar.default = {
        background_opacity = 0.8;
        border_width = 1.5;
        capsule = true;
        center = [
          "taskbar"
          "media"
        ];
        concave_edge_corners = false;
        end = [
          "tray"
          "private-link"
          "network"
          "bluetooth"
          "volume"
        ] ++ lib.optional (flakeHost == "laptop") "battery" ++ [
          "brightness"
          "clock"
          "session"
          "clipboard"
          "notifications"
        ];
        margin_ends = 48;
        padding = 12;
        radius = 80;
        start = [
          "control-center"
          "workspaces"
        ];
      };

      control_center = lib.mkIf (flakeHost == "desktop") {
        hidden_tabs = [ "power" ];
      };

      location = {
        address = "Moscow";
      };

      lockscreen_widgets = {
        enabled = false;
        schema_version = 2;
        widget_order = [ "lockscreen-login-box@eDP-2" ];

        grid = {
          cell_size = 16;
          major_interval = 4;
          visible = true;
        };

        widget."lockscreen-login-box@eDP-2" = {
          box_height = 70.0;
          box_width = 400.0;
          cx = 854.0;
          cy = 841.0;
          output = "eDP-2";
          rotation = 0.0;
          type = "login_box";

          settings = {
            background_color = "surface_variant";
            background_opacity = 0.88;
            background_radius = 12.0;
            center_password_text = false;
            input_opacity = 1.0;
            input_radius = 6.0;
            show_caps_lock = true;
            show_keyboard_layout = true;
            show_login_button = true;
            show_password_hint = true;
          };
        };
      };

      notifications = {
        show_actions = false;
      };
      osd = {
        hide_delay_ms = 1500;
      };
      shell = {
        app_icon_colorize = true;
        polkit_agent = true;
        launch_apps_as_systemd_services = true;

        # Noctalia captures text and images directly through Wayland data control.
        clipboard_enabled = true;
        clipboard_history_max_entries = 100;
        clipboard_keep_from_closed_apps = true;
        # Ctrl+V works for desktop apps, images, and our WezTerm paste binding.
        clipboard_auto_paste = "ctrl_v";
        panel = {
          clipboard_placement = "floating";
          clipboard_position = "center";
        };
      };

      theme = {
        mode = "dark";
        source = "builtin";
        builtin = "Eldritch"; # replaces Catppuccin
      };

      wallpaper = {
        enabled = true;
        transition_on_startup = true;
        default = {
          path = ./wp.png; # replaces /path/to/wallpapers/wallpaper.png
        };
      };

      widget = {
        private-link = {
          type = "local/private-link:status";
          actions.left = "panel-toggle control-center network";
        };

        battery = lib.mkIf (flakeHost == "laptop") {
          hide_when_full = true;
          hide_when_plugged = true;
        };

        # clock itself defaults to {:%H:%M} (24h); tooltip default is {:%a %d %b}
        clock = {
          tooltip_format = "{:%a %d.%m}";
        };

        brightness = {
          show_label = false;
        };

        media = {
          hide_when_no_media = true;
        };

        network = {
          show_label = false;
        };

        volume = {
          show_label = false;
        };
      };
    };
  }; # fix icons

  # Fix race condition: noctalia.service is Type=simple by default, so systemd marks it
  # "started" the moment the process forks — before the tray host and notification daemon
  # are actually ready. Apps in *-autostart.service declare After=noctalia.service, but
  # that ordering guarantee is meaningless with Type=simple.
  #
  # noctalia --daemon forks into the background and the parent exits only *after* the
  # shell has fully initialised. With Type=forking, systemd waits for that parent exit,
  # so noctalia.service reaches active state only when noctalia is genuinely ready.
  systemd.user.services.noctalia = lib.mkIf config.programs.noctalia.systemd.enable {
    Service = {
      Environment = [ "NOCTALIA_NETWORK_CARD=local/private-link:status" ];
      ExecStart = lib.mkForce "${lib.getExe config.programs.noctalia.package} --daemon";
      Type = lib.mkForce "forking";
    };
  };
  #home.packages = with pkgs; [
  # Fallback for GNOME apps
  #gnome-icon-theme
  # gtk2 console warning fix
  #gnome-themes-extra
  #];
  #home.sessionVariables.GTK2_RC_FILES = config.gtk.gtk2.configLocation;
  #gtk = {
  #  gtk2 = {
  #    configLocation = "${config.xdg.configHome}/gtk-2.0/gtkrc";
  #    iconTheme.package = with pkgs; gnome-icon-theme;
  #    iconTheme.name = "gnome";
  #  };
  #  iconTheme.package = with pkgs; kdePackages.breeze-icons;
  #  iconTheme.name = lib.mkForce (
  #    if (config.stylix.polarity == "light") then "breeze" else "breeze-dark"
  #  );
  #  theme.package = lib.mkForce (with pkgs; kdePackages.breeze-gtk);
  #  theme.name = lib.mkForce (if (config.stylix.polarity == "light") then "Breeze" else "Breeze-Dark");
  #};

  #  programs.noctalia-shell = {
  #    enable = true;
  #    settings = {
  #      appLauncher = {
  #        autoPasteClipboard = false;
  #        clipboardWatchImageCommand = "wl-paste --type image --watch cliphist store";
  #         clipboardWatchTextCommand = "wl-paste --type text --watch cliphist store";
  #       clipboardWrapText = true;
  #       customLaunchPrefix = "";
  #       customLaunchPrefixEnabled = false;
  #       enableClipPreview = true;
  #       enableClipboardHistory = true;
  #       enableSettingsSearch = true;
  #       enableWindowsSearch = true;
  #       iconMode = "tabler";
  #       ignoreMouseInput = false;
  #       pinnedApps = [ ];
  #       position = "center";
  #       screenshotAnnotationTool = "";
  #       showCategories = true;
  #       showIconBackground = false;
  #       sortByMostUsed = true;
  #       terminalCommand = "alacritty -e";
  #       useApp2Unit = false;
  #       viewMode = "list";
  #     };
  #
  #     audio = {
  #       cavaFrameRate = 30;
  #       mprisBlacklist = [ ];
  #       preferredPlayer = "mpv";
  #       visualizerType = "linear";
  #       volumeFeedback = false;
  #       volumeOverdrive = false;
  #       volumeStep = 5;
  #     };
  #
  #     bar = {
  #       autoHideDelay = 500;
  #       autoShowDelay = 150;
  #       backgroundOpacity = 1.0;
  #       barType = "framed";
  #       capsuleOpacity = 1.0;
  #       density = "compact";
  #       displayMode = "always_visible";
  #       floating = false;
  #       frameRadius = 24;
  #       frameThickness = 6;
  #       rightClickAction = "controlCenter";
  #       hideOnOverview = false;
  #       marginHorizontal = 4;
  #       marginVertical = 4;
  #       monitors = [ ];
  #       outerCorners = true;
  #       position = "top";
  #       screenOverrides = [ ];
  #       showCapsule = true;
  #       showOnWorkspaceSwitch = true;
  #       showOutline = false;
  #       useSeparateOpacity = false;
  #       widgets = {
  #         left = [
  #           {
  #             colorizeDistroLogo = false;
  #             colorizeSystemIcon = "none";
  #             customIconPath = "";
  #             enableColorization = false;
  #             icon = "noctalia";
  #             id = "ControlCenter";
  #             useDistroLogo = true;
  #           }
  #         ];
  #         center = [
  #           {
  #             characterCount = 2;
  #             colorizeIcons = false;
  #             emptyColor = "secondary";
  #             enableScrollWheel = true;
  #             focusedColor = "primary";
  #             followFocusedScreen = false;
  #             groupedBorderOpacity = 1.0;
  #             hideUnoccupied = false;
  #             iconScale = 0.7;
  #             id = "Workspace";
  #             labelMode = "none";
  #             occupiedColor = "secondary";
  #             pillSize = 0.6;
  #             reverseScroll = false;
  #             showApplications = false;
  #             showBadge = true;
  #             showLabelsOnlyWhenOccupied = true;
  #             unfocusedIconsOpacity = 1.0;
  #           }
  #           {
  #             compactMode = false;
  #             compactShowAlbumArt = true;
  #             compactShowVisualizer = false;
  #             hideMode = "hidden";
  #             hideWhenIdle = false;
  #             id = "MediaMini";
  #             maxWidth = 145;
  #             panelShowAlbumArt = true;
  #             panelShowVisualizer = true;
  #             scrollingMode = "hover";
  #             showAlbumArt = true;
  #             showArtistFirst = true;
  #             showProgressRing = true;
  #             showVisualizer = false;
  #             useFixedWidth = false;
  #             visualizerType = "linear";
  #           }
  #           {
  #             colorizeIcons = false;
  #             hideMode = "hidden";
  #             iconScale = 0.7;
  #             id = "Taskbar";
  #             maxTaskbarWidth = 50;
  #             onlyActiveWokspaces = false;
  #             onlySameOutput = false;
  #             showPinnedApps = true;
  #             showTitle = false;
  #           }
  #         ];
  #         right = [
  #           {
  #             blacklist = [ ];
  #             colorizeIcons = false;
  #             drawerEnabled = true;
  #             hidePassive = false;
  #             id = "Tray";
  #             pinned = [ ];
  #           }
  #           {
  #             displayMode = "onhover";
  #             id = "Bluetooth";
  #           }
  #           {
  #             displayMode = "onhover";
  #             id = "Network";
  #           }
  #           {
  #             displayMode = "onhover";
  #             id = "Volume";
  #             middleClickCommand = "pwvucontrol || pavucontrol";
  #           }
  #           {
  #             displayMode = "onhover";
  #             id = "Microphone";
  #             middleClickCommand = "pwvucontrol || pavucontrol";
  #           }
  #           {
  #             deviceNativePath = "__default__";
  #             displayMode = "graphic";
  #             hideIfIdle = true;
  #             hideIfNotDetected = true;
  #             id = "Battery";
  #             showNoctaliaPerformance = false;
  #             showPowerProfiles = false;
  #           }
  #           {
  #             displayMode = "forceOpen";
  #             id = "KeyboardLayout";
  #             showIcon = true;
  #           }
  #           {
  #             clockColor = "none";
  #             customFont = "";
  #             formatHorizontal = "HH:mm";
  #             formatVertical = "HH mm";
  #             id = "Clock";
  #             tooltipFormat = "HH:mm ddd, MMM dd";
  #             useCustomFont = false;
  #           }
  #           {
  #             hideWhenZero = false;
  #             hideWhenZeroUnread = false;
  #             id = "NotificationHistory";
  #             showUnreadBadge = true;
  #             unreadBadgeColor = "primary";
  #           }
  #         ];
  #       };
  #     };
  #
  #     brightness = {
  #       brightnessStep = 5;
  #       enableDdcSupport = false;
  #       enforceMinimum = true;
  #     };
  #
  #     calendar = {
  #       cards = [
  #         {
  #           enabled = true;
  #           id = "calendar-header-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "calendar-month-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "weather-card";
  #         }
  #       ];
  #     };
  #
  #     colorSchemes = {
  #       darkMode = true;
  #       generationMethod = "tonal-spot";
  #       manualSunrise = "06:30";
  #       manualSunset = "18:30";
  #       monitorForColors = "";
  #       predefinedScheme = "Noctalia (default)";
  #       schedulingMode = "off";
  #       useWallpaperColors = false;
  #     };
  #
  #     controlCenter = {
  #       cards = [
  #         {
  #           enabled = true;
  #           id = "profile-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "shortcuts-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "audio-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "brightness-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "weather-card";
  #         }
  #         {
  #           enabled = true;
  #           id = "media-sysmon-card";
  #         }
  #       ];
  #       diskPath = "/";
  #       position = "close_to_bar_button";
  #       shortcuts = {
  #         left = [
  #           {
  #             id = "Network";
  #           }
  #           {
  #             id = "Bluetooth";
  #           }
  #           {
  #             id = "WallpaperSelector";
  #           }
  #           {
  #             id = "NoctaliaPerformance";
  #           }
  #         ];
  #         right = [
  #           {
  #             id = "Notifications";
  #           }
  #           {
  #             id = "PowerProfile";
  #           }
  #           {
  #             id = "KeepAwake";
  #           }
  #           {
  #             id = "NightLight";
  #           }
  #         ];
  #       };
  #     };
  #
  #     desktopWidgets = {
  #       enabled = false;
  #       gridSnap = false;
  #       monitorWidgets = [ ];
  #     };
  #
  #     dock = {
  #       animationSpeed = 1.0;
  #       backgroundOpacity = 1.0;
  #       colorizeIcons = false;
  #       dockType = "floating";
  #       deadOpacity = 0.6;
  #       displayMode = "auto_hide";
  #       enabled = false;
  #       floatingRatio = 1.0;
  #       inactiveIndicators = false;
  #       monitors = [ ];
  #       onlySameOutput = true;
  #       pinnedApps = [ ];
  #       pinnedStatic = false;
  #       position = "bottom";
  #       size = 1.0;
  #     };
  #
  #     general = {
  #       allowPanelsOnScreenWithoutBar = true;
  #       allowPasswordWithFprintd = false;
  #       animationDisabled = false;
  #       animationSpeed = 1.0;
  #       autoStartAuth = false;
  #       avatarImage = "/home/ktvsky/.face";
  #       boxRadiusRatio = 1.0;
  #       clockFormat = "hh\\nmm\\dd.MM.yyyy";
  #       clockStyle = "custom";
  #       compactLockScreen = false;
  #       dimmerOpacity = 0.2;
  #       enableLockScreenCountdown = true;
  #       enableShadows = false;
  #       forceBlackScreenCorners = false;
  #       iRadiusRatio = 1.0;
  #       language = "";
  #       lockOnSuspend = true;
  #       lockScreenCountdownDuration = 10000;
  #       radiusRatio = 1.5;
  #       scaleRatio = 1.0;
  #       screenRadiusRatio = 1.0;
  #       shadowDirection = "bottom_right";
  #       shadowOffsetX = 2;
  #       shadowOffsetY = 3;
  #       showChangelogOnStartup = true;
  #       showHibernateOnLockScreen = false;
  #       showScreenCorners = false;
  #       showSessionButtonsOnLockScreen = true;
  #       telemetryEnabled = false;
  #     };
  #
  #     hooks = {
  #       darkModeChange = "";
  #       enabled = false;
  #       performanceModeDisabled = "";
  #       performanceModeEnabled = "";
  #       screenLock = "";
  #       screenUnlock = "";
  #       session = "";
  #       startup = "";
  #       wallpaperChange = "";
  #     };
  #
  #     location = {
  #       analogClockInCalendar = false;
  #       firstDayOfWeek = -1;
  #       hideWeatherCityName = false;
  #       hideWeatherTimezone = false;
  #       name = "Moscow";
  #       showCalendarEvents = true;
  #       showCalendarWeather = true;
  #       showWeekNumberInCalendar = false;
  #       use12hourFormat = false;
  #       useFahrenheit = false;
  #       weatherEnabled = true;
  #       weatherShowEffects = true;
  #     };
  #
  #     network = {
  #       bluetoothDetailsViewMode = "grid";
  #       bluetoothHideUnnamedDevices = false;
  #       bluetoothRssiPollIntervalMs = 10000;
  #       bluetoothRssiPollingEnabled = false;
  #       wifiDetailsViewMode = "grid";
  #       wifiEnabled = true;
  #     };
  #
  #     nightLight = {
  #       autoSchedule = true;
  #       dayTemp = "6500";
  #       enabled = false;
  #       forced = false;
  #       manualSunrise = "06:30";
  #       manualSunset = "18:30";
  #       nightTemp = "4000";
  #     };
  #
  #     notifications = {
  #       backgroundOpacity = 1.0;
  #       batteryCriticalThreshold = 5;
  #       batteryWarningThreshold = 20;
  #       criticalUrgencyDuration = 15;
  #       enableKeyboardLayoutToast = false;
  #       enableMediaToast = false;
  #       enabled = true;
  #       location = "top_right";
  #       lowUrgencyDuration = 3;
  #       monitors = [ ];
  #       normalUrgencyDuration = 8;
  #       overlayLayer = true;
  #       respectExpireTimeout = true;
  #       saveToHistory = {
  #         critical = true;
  #         low = true;
  #         normal = true;
  #       };
  #       sounds = {
  #         criticalSoundFile = "";
  #         enabled = false;
  #         excludedApps = "discord,firefox,chrome,chromium,edge";
  #         lowSoundFile = "";
  #         normalSoundFile = "";
  #         separateSounds = false;
  #         volume = 0.5;
  #       };
  #     };
  #
  #     osd = {
  #       autoHideMs = 2000;
  #       backgroundOpacity = 1.0;
  #       enabled = true;
  #       enabledTypes = [
  #         0
  #         1
  #         2
  #       ];
  #       location = "top_right";
  #       monitors = [ ];
  #       overlayLayer = true;
  #     };
  #
  #     sessionMenu = {
  #       countdownDuration = 10000;
  #       enableCountdown = true;
  #       largeButtonsLayout = "single-row";
  #       largeButtonsStyle = true;
  #       position = "center";
  #       powerOptions = [
  #         {
  #           action = "lock";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #         {
  #           action = "suspend";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #         {
  #           action = "hibernate";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #         {
  #           action = "reboot";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #         {
  #           action = "logout";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #         {
  #           action = "shutdown";
  #           command = "";
  #           countdownEnabled = true;
  #           enabled = true;
  #         }
  #       ];
  #       showHeader = true;
  #       showNumberLabels = true;
  #     };
  #
  #     settingsVersion = 47;
  #
  #     systemMonitor = {
  #       cpuCriticalThreshold = 90;
  #       cpuPollingInterval = 1000;
  #       cpuWarningThreshold = 80;
  #       criticalColor = "";
  #       diskAvailCriticalThreshold = 10;
  #       diskAvailWarningThreshold = 20;
  #       diskCriticalThreshold = 90;
  #       diskPollingInterval = 30000;
  #       diskWarningThreshold = 80;
  #       enableDgpuMonitoring = false;
  #       externalMonitor = "resources || missioncenter || jdsystemmonitor || corestats || system-monitoring-center || gnome-system-monitor || plasma-systemmonitor || mate-system-monitor || ukui-system-monitor || deepin-system-monitor || pantheon-system-monitor";
  #       gpuCriticalThreshold = 90;
  #       gpuPollingInterval = 3000;
  #       gpuWarningThreshold = 80;
  #       loadAvgPollingInterval = 3000;
  #       memCriticalThreshold = 90;
  #       memPollingInterval = 1000;
  #       memWarningThreshold = 80;
  #       networkPollingInterval = 1000;
  #       swapCriticalThreshold = 90;
  #       swapWarningThreshold = 80;
  #       tempCriticalThreshold = 90;
  #       tempWarningThreshold = 80;
  #       useCustomColors = false;
  #       warningColor = "";
  #     };
  #
  #     templates = {
  #       activeTemplates = [ ];
  #       enableUserTheming = false;
  #     };
  #
  #     ui = {
  #       bluetoothDetailsViewMode = "grid";
  #       bluetoothHideUnnamedDevices = false;
  #       boxBorderEnabled = false;
  #       networkPanelView = "wifi";
  #       panelBackgroundOpacity = 1.0;
  #       panelsAttachedToBar = true;
  #       settingsPanelMode = "attached";
  #       tooltipsEnabled = false;
  #       wifiDetailsViewMode = "grid";
  #     };
  #
  #     wallpaper = {
  #       automationEnabled = false;
  #       directory = "/home/ktvsky/Pictures/Wallpapers";
  #       enableMultiMonitorDirectories = false;
  #       enabled = true;
  #       fillColor = "#000000";
  #       fillMode = "crop";
  #       hideWallpaperFilenames = false;
  #       monitorDirectories = [ ];
  #       overviewEnabled = false;
  #       panelPosition = "follow_bar";
  #       randomIntervalSec = 300;
  #       setWallpaperOnAllMonitors = true;
  #       showHiddenFiles = false;
  #       solidColor = "#1a1a2e";
  #       sortOrder = "name";
  #       transitionDuration = 1500;
  #       transitionEdgeSmoothness = 0.05;
  #       transitionType = "random";
  #       useSolidColor = false;
  #       useWallhaven = false;
  #       viewMode = "single";
  #       wallhavenApiKey = "";
  #       wallhavenCategories = "111";
  #       wallhavenOrder = "desc";
  #       wallhavenPurity = "100";
  #       wallhavenQuery = "";
  #       wallhavenRatios = "";
  #       wallhavenResolutionHeight = "";
  #       wallhavenResolutionMode = "atleast";
  #       wallhavenResolutionWidth = "";
  #       wallhavenSorting = "relevance";
  #       wallpaperChangeMode = "random";
  #     };
  #   };
  # };
}
