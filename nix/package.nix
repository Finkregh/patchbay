{
  lib,
  python3Packages,
  src,
}:

let
  version = builtins.head (
    builtins.match ".*__version__ = \"([^\"]+)\".*" (
      builtins.readFile "${src}/src/patchbay/__init__.py"
    )
  );
in

python3Packages.buildPythonApplication {
  pname = "patchbay";
  inherit version src;

  pyproject = true;

  build-system = [ python3Packages.hatchling ];

  nativeBuildInputs = [ python3Packages.pythonRelaxDepsHook ];

  # nixpkgs' pinned releases of some dependencies are a little older than the
  # lower bounds in pyproject.toml (which tracks the container's uv lock).
  pythonRelaxDeps = true;

  dependencies = with python3Packages; [
    cryptography
    dulwich
    httpx
    networkx
    python-dotenv
    pyvmomi
    fastapi
    uvicorn
    jinja2
    mcp
    python-multipart
  ];

  pythonImportsCheck = [
    "patchbay"
    "patchbay.web"
  ];

  # The full pytest suite is large and exercises subprocess/tooling paths that
  # need extra tools; the import check and upstream CI cover runtime behavior.
  doCheck = false;

  meta = {
    description = "Unified visual console for homelab networks";
    homepage = "https://github.com/dsmorgan/patchbay";
    license = lib.licenses.mit;
    mainProgram = "patchbay";
    platforms = lib.platforms.linux;
  };
}
