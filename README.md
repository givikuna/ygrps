# ygrps

Methodology for grouping NixOS hosts on large multi-host configurations with flagging host groups and applying conditional logic for module evaluation and importing.

## Setup

Add `ygrps` to your `flake.nix` inputs:

```nix
{
    inputs = {
        nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
        ygrps.url = "github:givikuna/ygrps";
    };
}
```

Create a folder `groups` and file `default.nix` inside as `./groups/default.nix` in the root of your repository.

Example of said file:

```nix
{
    groups = {
        servers = {
            members = [ "orion" "hammond" ];
            excludes = [ "desktopers" ];
            description = "non-gui hosts";
        };

        desktopers = {
            members = [ "minotaur" "pilgrim" "colossus" ];
            excludes = [ "servers" ];
        };

        waylanders = {
            members = [ ];
            enforces = [ "desktopers" ];
        };

        nix-gamers = {
            members = [ "minotaur" ];
            enforces = [ "desktopers" ];
        };

        hyprlanders = {
            members = [ "minotaur" "pilgrim" ];
            enforces = [ "waylanders" ];
        };

        flatpakkers = [ "minotaur" "pilgrim" ]; #shorthand
    };
}
```

The `groups = { ... }` is optional too.

Once that exists, you have to inject per-host.

```nix
let
    ygrps-eval = inputs.ygrps.lib.eval {
        defs = ./groups/default.nix;

        # this is to catch typos and unknown hosts
        # very useful if you're as forgetful as me
        known-hosts = [
            "minotaur"
            "pilgrim"
            "colossus"
            "orion"
            "hammond"
        ];
    };

    mkHost = hostname:
        inputs.nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = (ygrps-eval.for-host hostname) // {
                inherit inputs hostname;
            };
            modules = [
                ./hosts/${hostname}/configuration.nix # or however your system is structured
                inputs.home-manager.nixosModules.home-manager # if you use hm
                inputs.ygrps.nixosModules.home-bridge
            ];
        };
in
{
    nixosConfigurations = {
        minotaur = mkHost "minotaur";
        orion    = mkHost "orion";
    };
}
```

You can now use both `groups` and `ygrps` inside modules.

As follows:

```Nix
{
    pkgs,
    groups,
    ygrps,
    ...
}:
ygrps.mk-if groups.desktopers {
    imports = [
        ./firefox.nix
    ] ++ ygrps.optionals (ygrps.any [ "flatpakkers" "desktopers" ]) [
        ./brave.nix
    ];

    home.packages = with pkgs; [
        chromium
        librewolf
    ];
}
```

You can also compose conditional blocks:

```Nix
{
  pkgs,
  groups,
  ygrps,
  ...
}:
ygrps.combine [
  (ygrps.mk-if groups.desktopers {
    imports = [ ./steam.nix ];
    home.packages = ygrps.optionals groups.nix-gamers (
      with pkgs;
      [
        mangohud
        lutris
        heroic
      ]
    );
  })

  (ygrps.mk-if
    (ygrps.all [
      "desktopers"
      "flatpakkers"
    ])
    {
      services.flatpak.packages = [
        "com.mojang.Minecraft"
      ];
    }
  )
]
```

Select lists cleanly:

```Nix
{ inputs, ygrps, ... }:
{
  imports = [
    inputs.agenix.nixosModules.default
  ]
  ++ ygrps.select-lists {
    nix-gamers = [ inputs.nix-gaming.nixosModules.wine ];
    flatpakkers = [ inputs.nix-flatpak.nixosModules.nix-flatpak ];
  };
}

```

- Note on custom `options`: If a module defines custom `options._`that other modules set unconditionally, keep the`options`block outside a top-level`ygrps.mk-if`.

## Validations

`ygrps` validates the graph, so that you have a reasonably secure/pure evaluation per host.

## Schema

Each entry in `groups` is either a list of hostnames (`[ "hostA" "hostB" ]`) or an attribute set with these allowed keys (group names cannot be `members`, `enforces`, `excludes`, `description`, `meta`, or `groups`):

| Key           | Type            | Default | Description                                                                  |
| ------------- | --------------- | ------- | ---------------------------------------------------------------------------- |
| `members`     | list of strings | `[ ]`   | Hosts directly assigned to this group.                                       |
| `enforces`    | list of strings | `[ ]`   | Groups automatically granted to members (resolved transitively, cycle-safe). |
| `excludes`    | list of strings | `[ ]`   | Groups incompatible with this group (checked symmetrically).                 |
| `description` | string          | —       | Optional summary, merged into `meta.description`.                            |
| `meta`        | attrset         | `{ }`   | Arbitrary user metadata exposed through `ygrps.graph.<name>.meta`.           |

## API Reference

### Flake Outputs

#### `lib.eval`

Evaluates a group definition file or attrset once for an entire fleet.

```nix
ygrps.lib.eval {
    defs = ./groups/default.nix; # nix path literal, absolute path string, or attrset
    known-hosts = null;          # optional list of allowed hostnames
    grps-args = "groups";        # name of boolean flags arg in modules
    lib-arg = "ygrps";           # name of helper library arg in modules
}
```

Returns:

| Attribute           | Description                                                                                        |
| ------------------- | -------------------------------------------------------------------------------------------------- |
| `for-host hostname` | Returns `{ ${grps-args} = ...; ${lib-arg} = ...; }` for `hostname`.                                |
| `hosts`             | Per-host resolution records (`host`, `direct`, `enforced`, `active`, `reasons-for`, `grps-flags`). |
| `effective-mems`    | Attrset mapping each group name to all effective member hostnames (direct + enforced).             |
| `graph`             | Normalized group graph including `transitive-enforces` and `effective-mems`.                       |
| `check`             | Forces validation of every discovered host (evaluates to `true` or throws on conflict).            |

#### `lib.for-host`

One-shot wrapper around `lib.eval` for single-host usage:

```nix
ygrps.lib.for-host {
    defs = ./groups/default.nix;
    host = "minotaur";
    known-hosts = null;
    grps-args = "groups";
    lib-arg = "ygrps";
}
```

#### `lib.mk-home-bridge` & `nixosModules.home-bridge`

Returns a NixOS module that forwards the group flags and helper library from `specialArgs` into `home-manager.extraSpecialArgs`.

- `nixosModules.home-bridge` uses the default names (`groups` and `ygrps`).
- `lib.mk-home-bridge { grps-args = "roles"; lib-arg = "yroles"; }` forwards custom argument names.

### Host-Bound Helpers (`ygrps` inside modules)

Every condition parameter (`cond`) accepts either a boolean (`groups.desktopers`) or a group name string (`"desktopers"`). Using strings validates that the group exists and fails fast on typos.

#### Predicates

| Function                  | Description                                                                  |
| ------------------------- | ---------------------------------------------------------------------------- |
| `ygrps.has "name"`        | `true` if the current host is in `"name"` (throws if `"name"` is undefined). |
| `ygrps.any [ cond ... ]`  | `true` if at least one condition holds.                                      |
| `ygrps.all [ cond ... ]`  | `true` if all conditions hold.                                               |
| `ygrps.none [ cond ... ]` | `true` if no condition holds.                                                |
| `ygrps.not cond`          | Logical negation of `cond`.                                                  |

#### Module & Value Builders

| Function                                                | Description                                                                                                 |
| ------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| `ygrps.mk-if cond body`                                 | Returns `body` (must be an attrset) when `cond` is true, otherwise `{ }`. Safe at module top level..        |
| `ygrps.mk-if-opt cond body`                             | Returns a NixOS `lib.mkIf`-compatible conditional option value (for individual options, not whole modules). |
| `ygrps.mk-if-else cond a b`                             | Returns `a` when `cond` is true, otherwise `b`.                                                             |
| `ygrps.optionals cond list`                             | Returns `list` when `cond` is true, otherwise `[ ]`.                                                        |
| `ygrps.optional cond item`                              | Returns `[ item ]` when `cond` is true, otherwise `[ ]`.                                                    |
| `ygrps.select-lists { grp = [...]; }`                   | Concatenates lists for every active group key (validates all keys).                                         |
| `ygrps.combine [ mod ... ]`                             | Merges non-empty conditional modules via `{ imports = ...; }`.                                              |
| `ygrps.switch { grp = val; } default`                   | Exclusive dispatch; returns `default` if none match, throws if more than one matches.                       |
| `ygrps.first [ { when = cond; value = val; } ] default` | Returns the first matching entry's `value`, or `default`.                                                   |

#### Introspection

| Attribute / Function   | Description                                                                           |
| ---------------------- | ------------------------------------------------------------------------------------- |
| `ygrps.host`           | Current hostname.                                                                     |
| `ygrps.active`         | All active group names on this host (direct + enforced).                              |
| `ygrps.direct`         | Group names directly assigned to this host.                                           |
| `ygrps.enforced`       | Group names inherited exclusively via `enforces`.                                     |
| `ygrps.why "name"`     | Provenance list (e.g. `[ "direct" "enforced by nix-gamers" ]`), or `[ ]` if inactive. |
| `ygrps.mems-of "name"` | All effective member hostnames of `"name"` across the fleet.                          |
| `ygrps.all-grps`       | List of all defined group names.                                                      |
| `ygrps.graph`          | Full normalized fleet group graph.                                                    |

## Hacking

### Argument Names

Rename `groups` and `ygrps` to anything that fits your flake:

```nix
{
    ygrps-eval = inputs.ygrps.lib.eval {
        defs = ./roles/fleet.nix;
        grps-args = "roles";
        lib-arg = "yroles";
    };
}
```

In nixosSystem modules:

```nix
(inputs.ygrps.lib.mk-home-bridge {
    grps-args = "roles";
    lib-arg = "yroles";
})

```

Modules then receive `{ roles, yroles, ... }:`.

### Fleet-Wide Validation Check

Add `ygrps-eval.check` to your test suite or flake checks so every host's rules are verified even when building a single machine:

```nix
{
    # evaluates the graph
    # passes with an empty derivation or throws on conflict
    checks.x86_64-linux.ygrps = assert ygrps-eval.check;
    inputs.nixpkgs.legacyPackages.x86_64-linux.runCommand "ygrps-check" { } "touch $out";
}
```

## License

MIT — see [LICENSE](./LICENSE).
