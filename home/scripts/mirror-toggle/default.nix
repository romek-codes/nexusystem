# - ## Mirror toggle
#-
#- Toggle all screens between mirroring and extending. Mirror copies the focused
#- screen onto every other screen; extend reloads Hyprland so the configured
#- monitor layout comes back.
#-
#- - `mirror-toggle` - Mirror/extend all screens.
{ pkgs, ... }:
let
  mirror-toggle = pkgs.writeShellApplication {
    name = "mirror-toggle";
    runtimeInputs = with pkgs; [ jq libnotify ];
    text = ''
      monitors=$(hyprctl monitors all -j)

      if jq -e 'any(.[]; .mirrorOf != "none")' <<<"$monitors" >/dev/null; then
        hyprctl reload >/dev/null
        notify-send "Mirror" "Extended"
        exit 0
      fi

      source=$(jq -r '.[] | select(.focused) | .name' <<<"$monitors")
      targets=$(jq -r --arg s "$source" '.[] | select(.name != $s and (.disabled | not)) | .description' <<<"$monitors")

      if [ -z "$targets" ]; then
        notify-send "Mirror" "No other screen connected"
        exit 0
      fi

      while read -r desc; do
        hyprctl eval "hl.monitor({ output = \"desc:$desc\", mode = \"preferred\", position = \"auto\", scale = 1, mirror = \"$source\" })" >/dev/null
      done <<<"$targets"
      notify-send "Mirror" "Mirroring $source"
    '';
  };
in
{
  home.packages = [ mirror-toggle ];
}
