# Projects the LLM role map (programs.mlx.roleMap) onto one host class: the
# catalog selection, preload roles, per-model concurrency, resident-worker
# count and the role -> physical id registry. A role belongs to a class when
# its model (with the class's own `roles` overrides applied) is one the class
# keeps. A class absent from the map projects nothing. A host may exclude a
# class model before projection; its catalog selection, preload and logical
# roles are then all omitted for that host.
#
# `concurrency` is one host's own per-model serving width, keyed by role-map
# model key. It wins over the shared catalog width for that host alone; naming
# a model the class does not keep is an error, not a silent no-op.
{
  lib,
  roleMap,
  concurrency ? { },
  excluded ? [ ],
}:
class:
let
  host = roleMap.hosts.${class} or null;
  classModels = if host == null then [ ] else host.resident ++ host.swap;
  unknownExcluded = lib.filter (key: !(lib.elem key classModels)) excluded;
  kept = lib.filter (key: !(lib.elem key excluded)) classModels;
  roles = roleMap.roles // (host.roles or { });
  classRoles = lib.filterAttrs (_: r: r.model != null && lib.elem r.model kept) roles;
  rolesOf = key: lib.attrNames (lib.filterAttrs (_: r: r.model == key) classRoles);
  # A resident model with no role has nothing to warm by name.
  residents = lib.filter (key: lib.elem key kept) (host.resident or [ ]);
  preloadable = lib.filter (key: rolesOf key != [ ]) residents;
  unkept = lib.filter (key: !(lib.elem key kept)) (lib.attrNames concurrency);
  widthOf = key: concurrency.${key} or roleMap.models.${key}.concurrency;
in
assert lib.assertMsg (unknownExcluded == [ ])
  "role-map exclusions name models the `${class}` class does not keep: ${lib.concatStringsSep ", " unknownExcluded}";
assert lib.assertMsg (unkept == [ ])
  "host modelConcurrency names models the `${class}` class does not keep: ${lib.concatStringsSep ", " unkept}";
{
  catalog = lib.genAttrs kept (key: {
    class = if lib.elem key host.resident then "resident" else "swap";
    roles = rolesOf key;
  });
  maxResidentWorkers = lib.length residents;
  preload = map (key: lib.head (rolesOf key)) preloadable;
  modelConcurrencyLimits = lib.listToAttrs (
    map (key: lib.nameValuePair roleMap.models.${key}.id (widthOf key)) kept
  );
  aiStackModels = lib.mapAttrs (_: r: roleMap.models.${r.model}.id) classRoles;
}
