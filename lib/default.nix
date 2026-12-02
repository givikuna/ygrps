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
    args: {
      home-manager.extraSpecialArgs = {
        ${grps-args} = args.${grps-args};
        ${lib-arg} = args.${lib-arg};
      };
    };
}
