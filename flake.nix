{
  description = "Patchbay — unified visual console for homelab networks";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      patchbayFor = pkgs: pkgs.callPackage ./nix/package.nix { src = self; };
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          patchbay = patchbayFor pkgs;
        in
        {
          patchbay = patchbay;
          default = patchbay;
        }
      );

      apps = forAllSystems (pkgs: {
        patchbay = {
          type = "app";
          program = "${self.packages.${pkgs.system}.patchbay}/bin/patchbay";
        };
        default = self.apps.${pkgs.system}.patchbay;
      });

      nixosModules = {
        patchbay = import ./nix/module.nix { inherit self; };
        default = self.nixosModules.patchbay;
      };

      # Package a simple Python collector plugin from a source tree. Useful for
      # local plugins (e.g. patchbay-powerline, patchbay-ssh's Python side) that
      # expose a `patchbay.collectors` entry point.
      lib = {
        mkPatchbayPlugin =
          pkgs:
          {
            pname,
            version ? "0.1.0",
            src,
            buildSystem ? [ pkgs.python3Packages.hatchling ],
            dependencies ? [ ],
            ...
          }@args:
          let
            extra = builtins.removeAttrs args [
              "pname"
              "version"
              "src"
              "buildSystem"
              "dependencies"
            ];
          in
          pkgs.python3Packages.buildPythonPackage (
            {
              inherit pname version src;
              pyproject = true;
              build-system = buildSystem;
              dependencies = dependencies;
            }
            // extra
          );
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            python3
            uv
            ruff
            nixfmt-rfc-style
          ];
          shellHook = ''
            echo "patchbay dev shell — use 'uv sync --locked --all-extras' for the Python environment"
          '';
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-rfc-style);
    };
}
