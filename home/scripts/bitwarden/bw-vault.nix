# bw-vault: official bw CLI with several vaults and an unlock that lasts between calls.
# Shared by bitwarden-menu and the Playwright MCP wrapper.
{ pkgs }:
pkgs.writeShellScriptBin "bw-vault" ''
  export PATH=${pkgs.bitwarden-cli}/bin:${pkgs.jq}/bin:${pkgs.coreutils}/bin:${pkgs.findutils}/bin:${pkgs.gnused}/bin:${pkgs.curl}/bin:${pkgs.util-linux}/bin:$PATH
  exec ${pkgs.bash}/bin/bash ${./bw-vault.sh} "$@"
''
