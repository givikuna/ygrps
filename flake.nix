{
  description = "Ergonomic methodology for grouping NixOS hosts on large multi-host configurations with conditional logic for module importing.";

  inputs = { };

  outputs =
    { self }:
    let
      lib = import ./lib;
    in
    {
      inherit lib;

      nixosModules.home-bridge = lib.mk-home-bridge { };
    };
}
