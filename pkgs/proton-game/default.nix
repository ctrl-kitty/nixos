{
  writeShellApplication,
  writeShellScript,
  lib,
  bubblewrap,
  gamescope,
  coreutils,
  pipewire,
  pulseaudio,
  bash,
  python3,
  fzf,
  steam-run,
}:

let
  # Only raw stereo samples leave the sandbox. Never give the game access
  # to the desktop audio server, its recording sources or its control API.
  runtime = writeShellScript "prun-runtime" ''
    export PATH=${
      lib.makeBinPath [
        bubblewrap
        coreutils
        bash
        python3
      ]
    }
    ${pulseaudio}/bin/pulseaudio -n --daemonize --exit-idle-time=-1 \
      --disallow-module-loading --disable-shm --log-target=stderr \
      -L 'module-pipe-sink file=/run/prun.pcm format=s16le rate=48000 channels=2' \
      -L 'module-native-protocol-unix auth-anonymous=1' || exit 1
    exec ${steam-run}/bin/steam-run "$@"
  '';
  bridge = writeShellScript "prun-bridge" ''
    set -euo pipefail
    [[ $DISPLAY =~ ^:([0-9]+)$ && $DISPLAY != "$PRUN_HOST_DISPLAY" ]] || exit 1
    socket=/tmp/.X11-unix/X''${DISPLAY#:}
    [[ -S $socket ]] || exit 1
    ${coreutils}/bin/mkfifo -m 600 "$PRUN_WORK/audio"
    ${pipewire}/bin/pw-cat --playback --raw --rate=48000 --channels=2 --format=s16 \
      --latency=20ms - <"$PRUN_WORK/audio" &
    player=$!
    trap 'kill "$player" 2>/dev/null || true' EXIT
    # Keep terminal file descriptors and escape sequences out of the game.
    status=0
    ${bubblewrap}/bin/bwrap --clearenv --setenv DISPLAY "$DISPLAY" \
      --ro-bind "$socket" "$socket" --bind "$PRUN_WORK/audio" /run/prun.pcm \
      "$@" </dev/null 2>&1 | LC_ALL=C ${coreutils}/bin/tr -d '\000-\010\013-\037\177' || status=$?
    echo "$status" >"$PRUN_WORK/status"
    exit "$status"
  '';
in
writeShellApplication {
  name = "proton-game";
  runtimeInputs = [
    python3
    fzf
    gamescope
  ];
  text = ''
    export PRUN_BRIDGE=${bridge} PRUN_RUNTIME=${runtime}
    exec python3 -I ${./launcher.py} "$@"
  '';
  derivationArgs.postCheck = ''
    PROTON_GAME_SOURCE=${./launcher.py} PYTHONDONTWRITEBYTECODE=1 \
      ${python3}/bin/python3 ${./test_launcher.py}
  '';
  meta = {
    description = "Run a Windows game offline with Proton, Bubblewrap and Gamescope";
    mainProgram = "proton-game";
    platforms = [ "x86_64-linux" ];
  };
}
