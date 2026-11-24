{ pkgs, lib, ... }:
let
  reh = pkgs.python3Packages.buildPythonApplication {
    pname = "reh";
    version = "0.1.0";
    src = ./.;
    pyproject = true;
    build-system = with pkgs.python3Packages; [ setuptools ];
    dependencies = with pkgs.python3Packages; [
      textual
    ];
    makeWrapperArgs = [ "--prefix" "PATH" ":" (lib.makeBinPath [ pkgs.ripgrep ]) ];
  };
in
{
  home.packages = [ reh ];
}
