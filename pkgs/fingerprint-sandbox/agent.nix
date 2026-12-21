{
  callPackage,
  lib,
  writeShellApplication,
}:
let
  sandbox = callPackage ./default.nix { };
in
writeShellApplication {
  name = "agent";
  text = ''
    exec ${lib.getExe sandbox} --agent "$@"
  '';
  meta = {
    description = "Launch the project-scoped agent VM from the current directory";
    mainProgram = "agent";
    inherit (sandbox.meta) platforms;
  };
}
