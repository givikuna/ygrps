{
  host-info,
  grp-names,
  effective-mems,
  raw-graph,
}:
let
  groups = host-info.grps-flags;

  has =
    name:
    if !(builtins.isString name) then
      throw "ygrps.has: expected a group name string"
    else if !(builtins.hasAttr name groups) then
      throw "ygrps: unknown group '${name}' (on host '${host-info.host}')"
    else
      groups.${name};

  resolve-cond =
    cond:
    if builtins.isBool cond then
      cond
    else if builtins.isString cond then
      has cond
    else
      throw "ygrps: condition must be a boolean or group name string";

  any =
    conds:
    if !(builtins.isList conds) then
      throw "ygrps.any: expected a list of conditions"
    else
      builtins.foldl' (
        acc: c:
        let
          v = resolve-cond c;
        in
        builtins.seq v (acc || v)
      ) false conds;

  all =
    conds:
    if !(builtins.isList conds) then
      throw "ygrps.all: expected a list of conditions"
    else
      builtins.foldl' (
        acc: c:
        let
          v = resolve-cond c;
        in
        builtins.seq v (acc && v)
      ) true conds;

  none =
    conds:
    if !(builtins.isList conds) then
      throw "ygrps.none: expected a list of conditions"
    else
      !(any conds);

  not = cond: !(resolve-cond cond);

  mk-if =
    cond: body:
    if !(resolve-cond cond) then
      { }
    else if !(builtins.isAttrs body) then
      throw "ygrps.mk-if: expected an attrset; use ygrps.mk-if-opt for option values or ygrps.optional(s) for imports"
    else
      body;

  mk-if-else =
    cond: thenVal: elseVal:
    if resolve-cond cond then thenVal else elseVal;

  mk-if-opt = cond: body: {
    _type = "if";
    condition = resolve-cond cond;
    content = body;
  };

  optionals = cond: list: if resolve-cond cond then list else [ ];
  optional = cond: item: if resolve-cond cond then [ item ] else [ ];

  select-lists =
    map-by-grp:
    builtins.concatLists (
      map (g: if has g then map-by-grp.${g} else [ ]) (
        builtins.attrNames (
          let
            mbg = map-by-grp;
          in
          mbg
        )
      )
    );

  validate-module =
    m:
    if
      builtins.isAttrs m
      && builtins.elem (m._type or null) [
        "if"
        "merge"
      ]
    then
      throw "ygrps.combine: received a '${m._type}' option value (e.g. from ygrps.mk-if-opt or ygrps.combine-opt); use ygrps.mk-if at module top level, or ygrps.combine-opt inside config/options"
    else
      true;

  combine =
    modules:
    if !(builtins.isList modules) then
      throw "ygrps.combine: expected a list of modules"
    else
      let
        checked = builtins.all validate-module modules;
        non-empty = builtins.filter (m: m != { }) modules;
      in
      builtins.seq checked (if non-empty == [ ] then { } else { imports = non-empty; });

  combine-opt =
    defs:
    if !(builtins.isList defs) then
      throw "ygrps.combine-opt: expected a list of option definitions"
    else
      {
        _type = "merge";
        contents = builtins.filter (d: d != { }) defs;
      };

  switch =
    cases: default:
    let
      matched = builtins.filter has (builtins.attrNames cases);
      count = builtins.length matched;
    in
    if count == 0 then
      default
    else if count == 1 then
      cases.${builtins.head matched}
    else
      throw "ygrps.switch: multiple groups matched on host '${host-info.host}': ${builtins.concatStringsSep ", " matched}";

  first =
    entries: default:
    let
      matched = builtins.filter (e: resolve-cond e.when) entries;
    in
    if matched == [ ] then default else (builtins.head matched).value;
in
{
  inherit
    has
    any
    all
    none
    not
    ;

  inherit
    mk-if
    mk-if-else
    mk-if-opt
    optionals
    optional
    select-lists
    combine
    combine-opt
    switch
    first
    ;

  host = host-info.host;
  active = host-info.active;
  direct = host-info.direct;
  enforced = host-info.enforced;
  why = g: if has g then host-info.reasons-for g else [ ];
  mems-of =
    g:
    if builtins.hasAttr g effective-mems then
      effective-mems.${g}
    else
      throw "ygrps.mems-of: unknown group '${g}'";
  all-grps = grp-names;
  graph = raw-graph;
}
