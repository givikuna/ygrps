let
  mkHelpers = import ./helpers.nix;

  unique = list: builtins.foldl' (acc: x: if builtins.elem x acc then acc else acc ++ [ x ]) [ ] list;

  allowed-keys = [
    "members"
    "enforces"
    "excludes"
    "description"
    "meta"
  ];

  is-group-def =
    v:
    builtins.isList v
    || (builtins.isAttrs v && builtins.any (k: builtins.elem k allowed-keys) (builtins.attrNames v));
in
{
  defs,
  known-hosts ? null,
  grps-args ? "groups",
  lib-arg ? "ygrps",
}:
let
  raw-defs = if builtins.isPath defs || builtins.isString defs then import defs else defs;

  raw-grps =
    if
      builtins.isAttrs raw-defs
      && builtins.attrNames raw-defs == [ "groups" ]
      && builtins.isAttrs raw-defs.groups
      && !(is-group-def raw-defs.groups)
    then
      raw-defs.groups
    else
      raw-defs;

  allowed-keys = [
    "members"
    "enforces"
    "excludes"
    "description"
    "meta"
  ];

  normalize-grp =
    name: def:
    if builtins.isList def then
      {
        members = def;
        enforces = [ ];
        excludes = [ ];
        meta = { };
      }
    else if builtins.isAttrs def then
      let
        unknown-keys = builtins.filter (k: !(builtins.elem k allowed-keys)) (builtins.attrNames def);
      in
      if unknown-keys != [ ] then
        throw "ygrps: group '${name}' has unknown key(s): ${builtins.concatStringsSep ", " unknown-keys}"
      else
        {
          members = def.members or [ ];
          enforces = def.enforces or [ ];
          excludes = def.excludes or [ ];
          meta = (def.meta or { }) // (if def ? description then { inherit (def) description; } else { });
        }
    else
      throw "ygrps: group '${name}' must be a list of hosts or an attrset { members, enforces, excludes }";

  norm-grps = builtins.mapAttrs normalize-grp raw-grps;
  grp-names = builtins.attrNames norm-grps;

  validate-refs =
    let
      check-grp =
        name: g:
        let
          bad-enforces = builtins.filter (t: !(builtins.hasAttr t norm-grps)) g.enforces;
          bad-excludes = builtins.filter (t: !(builtins.hasAttr t norm-grps)) g.excludes;
          bad-hosts =
            if known-hosts == null then [ ] else builtins.filter (h: !(builtins.elem h known-hosts)) g.members;
        in
        if bad-enforces != [ ] then
          throw "ygrps: group '${name}' enforces unknown group(s): ${builtins.concatStringsSep ", " bad-enforces}"
        else if bad-excludes != [ ] then
          throw "ygrps: group '${name}' excludes unknown group(s): ${builtins.concatStringsSep ", " bad-excludes}"
        else if bad-hosts != [ ] then
          throw "ygrps: group '${name}' lists unknown host(s): ${builtins.concatStringsSep ", " bad-hosts} (known: ${builtins.concatStringsSep ", " known-hosts})"
        else
          true;
    in
    builtins.all (name: check-grp name norm-grps.${name}) grp-names;

  transitive-enforces = builtins.seq validate-refs (
    builtins.listToAttrs (
      map (
        start:
        let
          go =
            visited: queue:
            if queue == [ ] then
              visited
            else
              let
                curr = builtins.head queue;
                rest = builtins.tail queue;
              in
              if builtins.elem curr visited then
                go visited rest
              else
                go (visited ++ [ curr ]) (rest ++ norm-grps.${curr}.enforces);
        in
        {
          name = start;
          value = builtins.filter (g: g != start) (go [ start ] norm-grps.${start}.enforces);
        }
      ) grp-names
    )
  );

  validate-static-excludes =
    let
      check-grp =
        g:
        let
          clsr = [ g ] ++ transitive-enforces.${g};
          conflicts = builtins.concatLists (
            map (
              x:
              map (excl: {
                source = x;
                target = excl;
              }) (builtins.filter (excl: builtins.elem excl clsr) norm-grps.${x}.excludes)
            ) clsr
          );
        in
        if conflicts != [ ] then
          let
            c = builtins.head conflicts;
          in
          throw "ygrps: static conflict in group '${g}': '${c.source}' excludes '${c.target}', but both are required by '${g}'"
        else
          true;
    in
    builtins.seq validate-refs (builtins.all check-grp grp-names);

  resolve-host =
    host:
    let
      direct = builtins.filter (g: builtins.elem host norm-grps.${g}.members) grp-names;

      reasons-for =
        g:
        (if builtins.elem g direct then [ "direct" ] else [ ])
        ++ (map (src: "enforced by ${src}") (
          builtins.filter (src: builtins.elem g transitive-enforces.${src}) direct
        ));

      active = unique (direct ++ builtins.concatLists (map (g: transitive-enforces.${g}) direct));
      enforced = builtins.filter (g: !(builtins.elem g direct)) active;

      validate-host =
        let
          conflicts =
            let
              f = excl: builtins.elem excl active;
            in
            builtins.concatLists (
              map (
                g:
                map (excl: {
                  source = g;
                  target = excl;
                }) (builtins.filter f norm-grps.${g}.excludes)
              ) active
            );
        in
        if conflicts != [ ] then
          let
            c = builtins.head conflicts;
            src-why = builtins.concatStringsSep ", " (reasons-for c.source);
            tgt-why = builtins.concatStringsSep ", " (reasons-for c.target);
          in
          throw "ygrps: conflict on host '${host}': group '${c.source}' (${src-why}) excludes '${c.target}' (${tgt-why})"
        else
          true;

      grps-flags = builtins.listToAttrs (
        map (g: {
          name = g;
          value = builtins.elem g active;
        }) grp-names
      );
    in
    builtins.seq validate-static-excludes (
      builtins.seq validate-host {
        inherit
          host
          direct
          enforced
          active
          reasons-for
          grps-flags
          ;
      }
    );

  discovered-hosts = unique (
    (if known-hosts != null then known-hosts else [ ])
    ++ builtins.concatLists (map (g: norm-grps.${g}.members) grp-names)
  );

  res-hosts = builtins.listToAttrs (
    map (h: {
      name = h;
      value = resolve-host h;
    }) discovered-hosts
  );

  effective-mems = builtins.listToAttrs (
    map (g: {
      name = g;
      value = builtins.filter (h: builtins.elem g res-hosts.${h}.active) discovered-hosts;
    }) grp-names
  );

  graph = builtins.mapAttrs (name: g: {
    inherit (g)
      members
      enforces
      excludes
      meta
      ;
    transitive-enforces = transitive-enforces.${name};
    effective-mems = effective-mems.${name};
  }) norm-grps;

  validate-all-hosts = builtins.seq validate-static-excludes (
    builtins.all (h: builtins.seq res-hosts.${h} true) discovered-hosts
  );

  for-host =
    hostname:
    if !(builtins.isString hostname) then
      throw "ygrps: for-host expected a hostname string"
    else if known-hosts != null && !(builtins.elem hostname known-hosts) then
      throw "ygrps: unknown host '${hostname}' (known: ${builtins.concatStringsSep ", " known-hosts})"
    else
      let
        host-info =
          if builtins.hasAttr hostname res-hosts then res-hosts.${hostname} else resolve-host hostname;
      in
      builtins.seq host-info {
        ${grps-args} = host-info.grps-flags;
        ${lib-arg} = mkHelpers {
          inherit
            host-info
            grp-names
            effective-mems
            ;
          raw-graph = graph;
        };
      };
in
{
  inherit
    for-host
    graph
    effective-mems
    ;
  hosts = res-hosts;
  check = validate-all-hosts;
}
