{
  description = "cardroom: offline card games";
  inputs.nixpkgs.url = "nixpkgs";
  outputs = { nixpkgs, ... }:
    let
      each = f: nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ]
        (s: f nixpkgs.legacyPackages.${s});
    in {
      devShells = each (p: { default = p.mkShellNoCC {
        packages = [ p.flutter p.just ];
        # The justfile passes this to plain `dart` only: Flutter's own builds
        # must not see it, since they would write into the read-only store.
        DART_FLUTTER_ROOT = "${p.flutter}";
      }; });
    };
}
