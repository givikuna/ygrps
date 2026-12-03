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
    args:
    let
      get-arg =
        name:
        if builtins.hasAttr name args then
          args.${name}
        else
          throw "ygrps.mk-home-bridge: '${name}' not found in specialArgs (inject via `specialArgs`, not `_module.args`, so top-level `imports` and `ygrps.mk-if` do not infinite-recurse)";
    in
    {
      home-manager.extraSpecialArgs = {
        ${grps-args} = get-arg grps-args;
        ${lib-arg} = get-arg lib-arg;
      };
    };
}
