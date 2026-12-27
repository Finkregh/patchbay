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

      devShells = forAllSystems (
        pkgs:
        let
          python = pkgs.python3.withPackages (
            ps: with ps; [
              # runtime + web extras
              cryptography
              dulwich
              httpx
              python-dotenv
              pyvmomi
              fastapi
              uvicorn
              jinja2
              mcp
              python-multipart
              # dev extras (pytest-xdist is what CI runs)
              pytest
              pytest-xdist
            ]
          );
        in
        {
          default = pkgs.mkShell {
            packages = [
              python
              pkgs.uv
              # formatting / linting / tests
              pkgs.ruff
              pkgs.shellcheck
              pkgs.nixfmt-rfc-style
              pkgs.nodejs # tests/test_routed_drawing.py runs the map JS in Node
              pkgs.git
              pkgs.curl
              pkgs.jq
              pkgs.openssh # ssh-keygen for config-backup history tests
              pkgs.sqlite
              # container/stack checks from scripts/*.sh
              pkgs.podman
              pkgs.podman-compose
              pkgs.docker-client
              pkgs.docker-compose
            ];
            shellHook = ''
              export PYTHONPATH="$PWD/src''${PYTHONPATH:+:$PYTHONPATH}"
              echo "patchbay dev shell"
              echo "  pytest -q -n auto   # unit + page-smoke tests, no network"
              echo "  patchbay demo --db /tmp/demo.db && PATCHBAY_DB=/tmp/demo.db patchbay web"
              echo "  uv sync --locked --all-extras   # optional, rebuilds .venv from uv.lock"
            '';
          };
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-rfc-style);
    };
}
