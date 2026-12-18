{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };
  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let pkgs = nixpkgs.legacyPackages.${system};
      in {
        devShells.default = pkgs.mkShell {
          packages = [ pkgs.actionlint pkgs.act pkgs.shellcheck pkgs.pre-commit pkgs.python3 pkgs.betterleaks pkgs.trivy pkgs.just];
          shellHook = ''
            printf '%s\n' \
              "Dev shell ready. Available tools:" \
              "  - actionlint" \
              "  - act" \
              "  - shellcheck" \
              "  - pre-commit" \
              "  - python3" \
              "  - betterleaks" \
              "  - trivy" \
              "  - just" \
              "" \
              "First time in this repo? Run: pre-commit install"
          '';
        };
      });
}
