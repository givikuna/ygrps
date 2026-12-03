let
  eval = import ./eval.nix;
in
{
  inherit eval;

  for-host =
    {
      defs,
      host,
      known-hosts ? null,
      grps-args ? "groups",
      lib-arg ? "ygrps",
    }:
    (eval {
      inherit
        defs
        known-hosts
        grps-args
        lib-arg
        ;
    }).for-host
      host;

  mk-home-bridge =
    {
      grps-args ? "groups",
      lib-arg ? "ygrps",
    }:
    {
      key = "ygrps-home-bridge:${grps-args}:${lib-arg}";

      imports = [
        (
          args:
          let
            get-arg =
              name:
              if builtins.hasAttr name args then
                args.${name}
              else if builtins.hasAttr name args.config._module.args then
                args.config._module.args.${name}
              else
                throw "ygrps.mk-home-bridge: '${name}' not found in specialArgs or _module.args";
          in
          {
            home-manager.extraSpecialArgs = {
              ${grps-args} = get-arg grps-args;
              ${lib-arg} = get-arg lib-arg;
            };
          }
        )
      ];
    };
}
