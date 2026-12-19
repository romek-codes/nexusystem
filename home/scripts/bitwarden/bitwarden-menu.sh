#!/usr/bin/env bash
# Bitwarden in rofi on top of bw-vault (official bw CLI): search all unlocked vaults,
# open an entry (details, type, copy, open URL), add, fully edit and delete entries.
# The entry list (no passwords) is cached next to the session; passwords are fetched per use.

hints="Enter/Alt+m: open  ·  Alt+1: type login  ·  Alt+2/3/4: type user/password/TOTP  ·  Alt+c/u/t: copy password/user/TOTP  ·  Alt+s: sync  ·  Alt+e: edit  ·  Alt+v: vault"
run="${XDG_RUNTIME_DIR:?}/bitwarden-vault"
clear_after=45
# Plain bw calls keep their CLI state here instead of ~/.config/Bitwarden CLI.
export BITWARDENCLI_APPDATA_DIR="$run/cli"

# "⏳" window while bw works (each bw call starts Node, 1-2 s). The pid lives in a file
# because most bw calls run in $(...) subshells; the next rofi, typing or exit closes it.
busy() {
	local pid
	pid=$(cat "$run/busy.pid" 2>/dev/null)
	[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && return
	command rofi -e "⏳ ${1:-Loading…}" -theme-str 'window { width: 360px; }' </dev/null >/dev/null 2>&1 &
	echo $! >"$run/busy.pid"
}

# Close the "⏳" window; returns 1 if none was open.
clear_busy() {
	local pid
	pid=$(cat "$run/busy.pid" 2>/dev/null) || return 1
	rm -f "$run/busy.pid"
	kill "$pid" 2>/dev/null || return 1
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		kill -0 "$pid" 2>/dev/null || break
		sleep 0.05
	done
}
trap clear_busy EXIT

# The rofi theme hides the prompt text, but these prompts are questions: show it.
rofi() {
	clear_busy
	command rofi -theme-str 'inputbar { children: [prompt, entry]; spacing: 16px; } prompt { font: inherit; text-color: @fg2; vertical-align: 0.5; } entry { placeholder: ""; }' "$@"
}

fail() {
	notify-send "Bitwarden" "$1" -i dialog-error
	exit 1
}

# bw on the vault of the current entry.
bv() {
	busy
	bw-vault "$vault" "$@"
}

# Typing goes to the focused window: close the "⏳" window first and let focus return.
wtype() {
	clear_busy && sleep 0.3
	command wtype "$@"
}

# Cache: id, folder, name, user, type, separated by \x1f (tabs would collapse empty columns).
refresh_cache() {
	local folders
	busy "Loading entries…"
	folders=$(bw-vault "$1" list folders) || return 1
	bw-vault "$1" list items | jq -r --argjson f "$folders" '
		($f | map(select((.id // "") != "") | {(.id): .name}) | add // {}) as $names
		| .[] | [.id, ($names[.folderId // ""] // ""), .name, (.login.username // ""), (.type | tostring)] | map(gsub("[\n\u001f]"; " ")) | join("\u001f")
	' >"$run/$1.rows.tmp" && mv "$run/$1.rows.tmp" "$run/$1.rows"
}

# Escape text for rofi's pango markup.
esc() {
	local s=${1//&/\&amp;}
	s=${s//</\&lt;}
	printf '%s' "${s//>/\&gt;}"
}

# Copy a value; "secret" as $3 clears it again after $clear_after seconds.
# Always marked sensitive, so the clipboard history skips it.
copy() {
	local label=$1 value=$2
	clear_busy
	printf '%s' "$value" | wl-copy --sensitive --type text/plain
	if [ "$3" != secret ]; then
		notify-send "Bitwarden" "Copied $label"
		return
	fi
	notify-send "Bitwarden" "Copied $label (clears in $clear_after s)"
	(
		sleep "$clear_after"
		[ "$(wl-paste -n 2>/dev/null)" = "$value" ] && wl-copy --clear
	) &
	disown
}

# Ask for a password: generate one or type it twice. Prints it, or returns 1 on cancel.
ask_password() {
	local method pw repeat choice
	method=$(printf 'Generate password\nType password\n' | rofi -dmenu -i -no-custom -p "Password") || return 1
	if [ "$method" = "Generate password" ]; then
		while true; do
			busy "Generating…"
			pw=$(bv generate -ulns --length 24)
			choice=$(printf 'Use this password\nGenerate another\n' |
				rofi -dmenu -i -no-custom -p "Generated" -mesg "$(printf '%s' "$pw" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')") || return 1
			[ "$choice" = "Use this password" ] && break
		done
		printf '%s\n' "$pw"
		return
	fi
	pw=$(rofi -dmenu -password -p "Password" -l 0) || return 1
	[ -z "$pw" ] && return 1
	repeat=$(rofi -dmenu -password -p "Repeat password" -l 0) || return 1
	[ "$pw" = "$repeat" ] || {
		notify-send "Bitwarden" "Passwords do not match" -i dialog-error
		return 1
	}
	printf '%s\n' "$pw"
}

# Single-line input pre-filled with the current value. Esc returns 1 (keep old value).
ask_value() {
	rofi -dmenu -p "$1" -l 0 -filter "$2"
}

# Edit a list of lines (stdin): pick a line to change it (empty = delete),
# "+ Add" appends, "✓ Done" returns the list. Esc returns 1 (discard changes).
edit_list() {
	local prompt=$1 idx n new
	local -a items
	mapfile -t items
	while true; do
		n=${#items[@]}
		idx=$({
			((n)) && printf '%s\n' "${items[@]}"
			printf '+ Add\n✓ Done\n'
		} | rofi -dmenu -i -no-custom -p "$prompt" -format i) || return 1
		if [ "$idx" -eq $((n + 1)) ]; then
			break
		elif [ "$idx" -eq "$n" ]; then
			new=$(rofi -dmenu -p "$prompt" -l 0) && [ -n "$new" ] && items+=("$new")
		else
			new=$(ask_value "$prompt (empty = delete)" "${items[$idx]}") || continue
			if [ -z "$new" ]; then
				unset 'items[idx]'
				items=("${items[@]}")
			else
				items[idx]=$new
			fi
		fi
	done
	((${#items[@]})) && printf '%s\n' "${items[@]}"
	return 0
}

# Fields of card (3), identity (4) and SSH key (5) entries: [path, label, secret].
specs_jq='def specs: {
	"3": [["card.cardholderName", "Cardholder", false], ["card.brand", "Brand", false],
		["card.number", "Number", true], ["card.expMonth", "Expiry month", false],
		["card.expYear", "Expiry year", false], ["card.code", "Security code", true]],
	"4": [["identity.title", "Title", false], ["identity.firstName", "First name", false],
		["identity.middleName", "Middle name", false], ["identity.lastName", "Last name", false],
		["identity.username", "Username", false], ["identity.company", "Company", false],
		["identity.email", "Email", false], ["identity.phone", "Phone", false],
		["identity.address1", "Address 1", false], ["identity.address2", "Address 2", false],
		["identity.address3", "Address 3", false], ["identity.city", "City", false],
		["identity.state", "State", false], ["identity.postalCode", "Postal code", false],
		["identity.country", "Country", false], ["identity.ssn", "Social security number", true],
		["identity.passportNumber", "Passport number", true], ["identity.licenseNumber", "License number", true]],
	"5": [["sshKey.publicKey", "Public key", false], ["sshKey.keyFingerprint", "Fingerprint", false],
		["sshKey.privateKey", "Private key", true]]
};'

# --- Whole entry in $EDITOR ------------------------------------------------------------
# One "Label: value" line per field, notes below the separator line. Used by "Edit all
# fields" and "+ New entry"; single fields stay Alt+e in rofi.

notes_sep="--- Notes (everything below this line) ---"

# $item -> text. $1 = folders JSON.
entry_text() {
	jq -r --argjson folders "$1" --arg vault "$vault" --arg sep "$notes_sep" "$specs_jq"'
		def v: if . == null then "" else tostring end;
		. as $it
		| ({"1": "login", "2": "secure note", "3": "card", "4": "identity", "5": "SSH key"}[.type | tostring]) as $kind
		| "# \(if (.name // "") == "" then "New entry" else .name end) [\($vault)]: \($kind)",
		  "# Save and quit to apply. Quit without saving, or empty the file, to cancel.",
		  "# Empty value = field cleared. Repeat URL or Field lines for more.",
		  "# Custom fields: \"Field <name>: value\", hidden/boolean: \"Field <name> (hidden): value\"",
		  "",
		  "Name: \(.name | v)",
		  "Folder: \(.folderId as $f | if $f == null then "" else ($folders | map(select(.id == $f))[0].name // "") end)",
		  (if .type == 1 then
			"Username: \(.login.username | v)",
			"Password: \(.login.password | v)",
			"TOTP secret: \(.login.totp | v)",
			(if (.login.uris // []) == [] then "URL: " else ((.login.uris // [])[] | "URL: \(.uri)") end),
			((.login.fido2Credentials // [])[]
				| "# Passkey: \(.rpId // .rpName // "?") \(.userName // "") (read-only, delete it in the entry view)")
		  else empty end),
		  ((specs[.type | tostring] // [])[] as $s
			| if $s[0] == "sshKey.privateKey" then "# Private key: multi-line, edit it in the Bitwarden app"
			  else "\($s[1]): \($it | getpath($s[0] | split(".")) | v)" end),
		  ((.fields // [])[] | select(.type != 3)
			| "Field \(.name)\(if .type == 1 then " (hidden)" elif .type == 2 then " (boolean)" else "" end): \(.value | v)"),
		  ((.attachments // [])[] | "# Attachment: \(.fileName) (read-only, manage it in the entry view)"),
		  "",
		  $sep,
		  (.notes // "")
	' <<<"$item"
}

# text ($t) + $item (stdin) -> new item, or a jq error with a readable message.
parse_jq='
	def nz: if . == "" then null else . end;
	($t | split("\n")) as $lines
	| ($lines | index([$sep])) as $at
	| if $at == null then error("The line \"\($sep)\" is missing, put it back above the notes") else . end
	| ($lines[$at + 1:] | join("\n") | sub("\n+$"; "")) as $notes
	| [$lines[:$at][] | select(test("^\\s*(#|$)") | not)
		| if test("^[^:]+:") then capture("^(?<k>[^:]+):\\s?(?<v>.*)$")
		  else error("Line without \"Label:\" → \(.)") end] as $kv
	| (specs[.type | tostring] // [] | map(select(.[0] != "sshKey.privateKey")) | map({(.[1]): .[0]}) | add // {}) as $paths
	| (["Name", "Folder"] + (if .type == 1 then ["Username", "Password", "TOTP secret", "URL"] else [] end)) as $plain
	| ([$kv[] | select(((.k | IN($plain[])) or $paths[.k] != null or (.k | startswith("Field "))) | not)] | first) as $bad
	| if $bad != null then error("Unknown label \"\($bad.k)\" (allowed: \(($plain + ($paths | keys)) | join(", ")), Field <name>)") else . end
	| def one($k): [$kv[] | select(.k == $k) | .v] | last;
	  (one("Name") // "") as $name
	| if $name == "" then error("Name is empty") else . end
	| (one("Folder") // "") as $fname
	| (if $fname == "" or $fname == "No Folder" then null
	   else ($folders | map(select(.name == $fname))[0].id
	         // error("Folder \"\($fname)\" does not exist (existing: \($folders | map(.name) | join(", ")))")) end) as $fid
	| [$kv[] | select(.k | startswith("Field "))
		| (.k | capture("^Field (?<n>.+?)(?: \\((?<t>hidden|boolean)\\))?$")) as $f
		| {name: $f.n, value: .v, type: ({"hidden": 1, "boolean": 2}[$f.t // ""] // 0), linkedId: null}] as $fields
	| .name = $name | .folderId = $fid | .notes = ($notes | nz)
	| .fields = $fields + [(.fields // [])[] | select(.type == 3)]
	| if .type == 1 then
		(.login.uris // []) as $old
		| .login.username = (one("Username") // "" | nz)
		| .login.password = (one("Password") // "" | nz)
		| .login.totp = (one("TOTP secret") // "" | nz)
		| .login.uris = [$kv[] | select(.k == "URL" and .v != "") | .v as $u
			| ($old | map(select(.uri == $u)) | first) // {match: null, uri: $u}]
	  else . end
	| reduce ($kv[] | select($paths[.k] != null)) as $e (.; setpath($paths[$e.k] | split("."); $e.v | nz))
'

# Open $1 in $EDITOR in its own floating foot window (not tmux), which closes with the editor.
# Terminal editors only: GUI editors (VS Code, Sublime, Zed, ...) keep backups and history of
# the file on disk, so they get nvim instead.
open_editor() {
	local -a cmd
	read -ra cmd <<<"${EDITOR:-nvim}"
	case "$(basename "${cmd[0]}")" in
	code | codium | code-insiders | cursor | subl | sublime_text | zed | zeditor | gedit | gnome-text-editor | kate) cmd=(nvim) ;;
	esac
	# vim/nvim: no swap, undo, backup or history files, so nothing secret lands on disk.
	case "$(basename "${cmd[0]}")" in
	nvim | vim) cmd+=(-n -i NONE --cmd 'set noundofile nobackup nowritebackup nomodeline') ;;
	esac
	clear_busy
	foot --app-id=bitwarden-edit -e "${cmd[@]}" "$1" 2>/dev/null
}

# Edit $item in the editor. Returns 1 if cancelled (unchanged, emptied, or quit without saving).
# A line it can't read reopens the editor with the error on top.
edit_in_editor() {
	local folders file before after msg new
	folders=$(bv list folders) || fail "Could not load folders"
	file=$(mktemp -p "$run" edit.XXXXXX) # private RAM-only dir
	# shellcheck disable=SC2064
	trap "rm -f '$file' '$run/parse-err'; clear_busy" EXIT
	entry_text "$folders" >"$file"
	while true; do
		before=$(<"$file")
		open_editor "$file"
		after=$(<"$file")
		if [ "$after" = "$before" ] || ! grep -v '^\s*#' "$file" | grep -vxF -- "$notes_sep" | grep -q '[^[:space:]]'; then
			rm -f "$file"
			notify-send "Bitwarden" "Nothing changed"
			return 1
		fi
		if new=$(jq --rawfile t "$file" --argjson folders "$folders" --arg sep "$notes_sep" \
			"$specs_jq$parse_jq" <<<"$item" 2>"$run/parse-err"); then
			item=$new
			rm -f "$file" "$run/parse-err"
			return 0
		fi
		msg=$(sed -n 's/^jq: error (at [^)]*): //p' "$run/parse-err" | head -1)
		{
			echo "# ERROR: ${msg:-could not read the file} (fix it and save, or quit without saving to cancel)"
			grep -v '^# ERROR: ' <<<"$after"
		} >"$file"
	done
}

# New entry: pick type and vault, then fill it in the editor.
add_entry() {
	local kind
	kind=$(printf 'Login\nSecure note\nCard\nIdentity\n' | rofi -dmenu -i -no-custom -p "New entry type" -format i) || exit 0
	if [ "${#unlocked[@]}" -gt 1 ]; then
		vault=$(printf '%s\n' "${unlocked[@]}" | rofi -dmenu -i -no-custom -p "Vault") || exit 0
	else
		vault=${unlocked[0]}
	fi
	item=$(jq -n --argjson t $((kind + 1)) "$specs_jq"'
		{type: $t, name: "", notes: null, favorite: false, fields: [], reprompt: 0, folderId: null}
		| if $t == 1 then .login = {username: null, password: null, totp: null, uris: []}
		  elif $t == 2 then .secureNote = {type: 0}
		  else reduce specs[$t | tostring][] as $s (.; setpath($s[0] | split("."); null)) end')
	if [ "$kind" = 0 ]; then
		# via the environment, not argv (process list)
		item=$(PW=$(bv generate -ulns --length 24) jq '.login.password = env.PW' <<<"$item")
	fi
	edit_in_editor || exit 0
	busy "Saving…"
	printf '%s' "$item" | bv create item >/dev/null || fail "Add failed"
	refresh_cache "$vault"
	notify-send "Bitwarden" "Added $(jq -r .name <<<"$item")"
}

# Whole entry in the editor, saved on success. Returns 1 if cancelled.
edit_entry() {
	item=$(bv get item "$id") || fail "Could not load entry"
	edit_in_editor || return 1
	busy "Saving…"
	save_item
	notify-send "Bitwarden" "Saved $(jq -r .name <<<"$item")"
}

# Save $item, then keep the copy bw returns: the server bumps the revision date on every
# save and rejects a later save that still carries the old one ("out of date").
save_item() {
	local saved
	saved=$(printf '%s' "$item" | bv edit item "$id" 2>"$run/save-err") ||
		fail "Save failed: $(tail -n 2 "$run/save-err")"
	if [ -n "$saved" ]; then item=$saved; else item=$(bv get item "$id"); fi
	refresh_cache "$vault"
}

delete_item() {
	local answer
	answer=$(printf 'Cancel\nMove to trash\n' |
		rofi -dmenu -i -no-custom -p "Move $(jq -r .name <<<"$item") to trash?") || return 1
	[ "$answer" = "Move to trash" ] || return 1
	bv delete item "$id" >/dev/null || fail "Delete failed"
	refresh_cache "$vault"
	notify-send "Bitwarden" "Moved $(jq -r .name <<<"$item") to trash"
}

confirm() {
	[ "$(printf 'Cancel\n%s\n' "$1" | rofi -dmenu -i -no-custom -p "$2")" = "$1" ]
}

# Pick a file with rofi's file browser; prints its path. Returns 1 on cancel.
pick_file() {
	local tmp path
	tmp=$(mktemp -d)
	printf '#!/bin/sh\nprintf "%%s" "$1" >"%s/path"\n' "$tmp" >"$tmp/pick"
	chmod +x "$tmp/pick"
	rofi -modi filebrowser -show filebrowser -filebrowser-command "$tmp/pick" -filebrowser-directory "$HOME"
	# rofi starts the command in the background.
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		[ -s "$tmp/path" ] && break
		sleep 0.2
	done
	path=$(cat "$tmp/path" 2>/dev/null)
	rm -rf "$tmp"
	[ -f "$path" ] && printf '%s\n' "$path"
}

add_attachment() {
	local path
	path=$(pick_file) || return 1
	bv create attachment --file "$path" --itemid "$id" >/dev/null ||
		fail "Upload failed (bitwarden.com needs Premium for attachments)"
	item=$(bv get item "$id") || fail "Could not reload entry"
	notify-send "Bitwarden" "Attached $(basename "$path")"
}

# Save attachment $1 (index) to ~/Downloads and open it.
open_attachment() {
	local att_id file dest
	att_id=$(jq -r --argjson i "$1" '.attachments[$i].id' <<<"$item")
	file=$(jq -r --argjson i "$1" '.attachments[$i].fileName' <<<"$item")
	dest="$HOME/Downloads/$file"
	mkdir -p "$HOME/Downloads"
	bv get attachment "$att_id" --itemid "$id" --output "$dest" >/dev/null || fail "Download failed"
	notify-send "Bitwarden" "Saved to ~/Downloads/$file"
	xdg-open "$dest" >/dev/null 2>&1 &
}

delete_attachment() {
	local file
	file=$(jq -r --argjson i "$1" '.attachments[$i].fileName' <<<"$item")
	confirm "Delete attachment" "Delete $file?" || return 1
	bv delete attachment "$(jq -r --argjson i "$1" '.attachments[$i].id' <<<"$item")" --itemid "$id" >/dev/null ||
		fail "Delete failed"
	item=$(bv get item "$id") || fail "Could not reload entry"
}

# Change one field of $item in place. $1 = kind, $2 = index or path, $3 = label.
# Returns 1 if cancelled or not editable (item unchanged).
edit_field() {
	local value pw lines name
	case "$1" in
	name)
		value=$(ask_value "Name" "$(jq -r .name <<<"$item")") && [ -n "$value" ] &&
			item=$(jq --arg v "$value" '.name = $v' <<<"$item")
		;;
	user)
		value=$(ask_value "Username" "$(jq -r '.login.username // ""' <<<"$item")") &&
			item=$(jq --arg v "$value" '.login.username = (if $v == "" then null else $v end)' <<<"$item")
		;;
	password)
		pw=$(ask_password) && item=$(jq --arg v "$pw" '.login.password = $v' <<<"$item")
		;;
	totp)
		value=$(rofi -dmenu -password -p "TOTP secret (empty = remove)" -l 0) &&
			item=$(jq --arg v "$value" '.login.totp = (if $v == "" then null else $v end)' <<<"$item")
		;;
	url)
		value=$(ask_value "URL (empty = delete)" "$(jq -r --argjson i "$2" '.login.uris[$i].uri' <<<"$item")") &&
			item=$(jq --argjson i "$2" --arg v "$value" '
				if $v == "" then .login.uris |= del(.[$i]) else .login.uris[$i].uri = $v end' <<<"$item")
		;;
	notes)
		lines=$(jq -r '(.notes // "") | select(. != "")' <<<"$item" | edit_list "Notes line") &&
			item=$(jq --arg l "$lines" '.notes = (if $l == "" then null else $l end)' <<<"$item")
		;;
	field)
		# Rename and/or change the value; the field keeps its type (hidden stays hidden).
		name=$(ask_value "Field name (empty = delete)" "$(jq -r --argjson i "$2" '.fields[$i].name' <<<"$item")") || return 1
		if [ -z "$name" ]; then
			item=$(jq --argjson i "$2" '.fields |= del(.[$i])' <<<"$item")
			return
		fi
		value=$(ask_value "$name" "$(jq -r --argjson i "$2" '.fields[$i].value // ""' <<<"$item")") &&
			item=$(jq --argjson i "$2" --arg n "$name" --arg v "$value" '.fields[$i].name = $n | .fields[$i].value = $v' <<<"$item")
		;;
	path | spath)
		if [ "$2" = sshKey.privateKey ]; then
			notify-send "Bitwarden" "Multi-line private keys can't be edited in rofi; use the Bitwarden app" -i dialog-warning
			return 1
		fi
		value=$(ask_value "$3" "$(jq -r --arg p "$2" 'getpath($p | split(".")) // ""' <<<"$item")") &&
			item=$(jq --arg p "$2" --arg v "$value" 'setpath($p | split("."); if $v == "" then null else $v end)' <<<"$item")
		;;
	passkey)
		confirm "Delete passkey" "Delete this passkey? It can't be recreated here" &&
			item=$(jq --argjson i "$2" '.login.fido2Credentials |= del(.[$i])' <<<"$item")
		;;
	*) return 1 ;;
	esac
}

type_login() {
	sleep 0.3
	[ -n "$1" ] && wtype -- "$1" && wtype -k Tab
	wtype -- "$2"
}

# One row per field: Enter copies it (URL: opens, attachment: downloads), Alt+e edits just
# that field and saves, Alt+1-4 type, Alt+c/u/t copy. Returns 0 for "Back" or Esc (back to the list), exits after
# copy/type/open.
view_entry() {
	local show=false rows kind idx label choice key user pw totp_code value secret
	item=$(bv get item "$id") || fail "Could not load entry"

	while true; do
		user=$(jq -r '.login.username // ""' <<<"$item")
		pw=$(jq -r '.login.password // ""' <<<"$item")
		totp_code=""
		[ "$(jq -r '.login.totp // ""' <<<"$item")" != "" ] && totp_code=$(bv get totp "$id" 2>/dev/null)

		# Rows: kind <tab> index or path <tab> text (only the text is shown).
		rows=$(jq -r --arg totp "$totp_code" --argjson show "$show" "$specs_jq"'
			def row(k; i; t): "\(k)\t\(i)\t\(t)";
			def oneline: tostring | split("\n") | join(" ⏎ ");
			. as $it
			| (if .type == 1 then row("type"; 0; "⌨ Type username + password") else empty end),
			row("name"; 0; "Name: \(.name)"),
			(if .type == 1 then
				row("user"; 0; "Username: \(.login.username // "")"),
				row("password"; 0; "Password: \(if $show then (.login.password // "") else "••••••••" end)"),
				row("totp"; 0; "TOTP: \(if $totp != "" then $totp else "—" end)"),
				(.login.uris // [] | to_entries[] | row("url"; .key; "URL: \(.value.uri)")),
				(.login.fido2Credentials // [] | to_entries[]
					| row("passkey"; .key; "🔑 Passkey: \(.value.rpId // .value.rpName // "?") \(.value.userName // "")"))
			else empty end),
			((specs[.type | tostring] // [])[] as $s
				| ($it | getpath($s[0] | split("."))) as $v
				| select($v != null and $v != "")
				| row(if $s[2] then "spath" else "path" end; $s[0];
					"\($s[1]): \(if $s[2] and ($show | not) then "••••••••" else ($v | oneline) end)")),
			(.fields // [] | to_entries[]
				| row("field"; .key; "\(.value.name): \(if .value.type == 1 and ($show | not) then "••••" else (.value.value // "") end)")),
			row("notes"; 0; "Notes: \((.notes // "—") | oneline)"),
			(.attachments // [] | to_entries[] | row("attach"; .key; "📎 \(.value.fileName) (\(.value.sizeName // ""))")),
			row("addattach"; 0; "📎 Add attachment"),
			row("show"; 0; if $show then "👁 Hide secrets" else "👁 Show secrets" end),
			row("edit"; 0; "✎ Edit all fields"),
			row("delete"; 0; "🗑 Move to trash"),
			row("back"; 0; "← Back")
		' <<<"$item")

		choice=$(printf '%s\n' "$rows" |
			rofi -dmenu -i -no-custom -p "$(jq -r .name <<<"$item") [$vault]" \
				-mesg "Enter: copy (URL: open, 📎: download)  ·  Alt+e: edit or delete this field  ·  Alt+1-4: type  ·  Alt+c/u/t: copy password/user/TOTP" \
				-display-columns 3 -display-column-separator '\t' \
				-kb-custom-1 Alt+1 -kb-custom-2 Alt+2 -kb-custom-3 Alt+3 -kb-custom-4 Alt+4 \
				-kb-custom-5 Alt+e -kb-custom-6 Alt+c -kb-custom-7 Alt+u -kb-custom-8 Alt+t)
		key=$?
		[ "$key" -eq 0 ] || [ "$key" -ge 10 ] || return 0 # Esc: back to the list
		kind=$(cut -f1 <<<"$choice")
		idx=$(cut -f2 <<<"$choice")
		label=$(cut -f3 <<<"$choice" | sed 's/:.*//')

		case "$key" in
		10) type_login "$user" "$pw" ;;
		11) sleep 0.3 && wtype -- "$user" ;;
		12) type_login "" "$pw" ;;
		13)
			[ -n "$totp_code" ] || fail "No TOTP for this entry"
			sleep 0.3 && wtype -- "$totp_code"
			;;
		14) # Alt+e: edit/delete the selected field and save right away
			case "$kind" in
			attach) delete_attachment "$idx" ;;
			addattach) add_attachment ;;
			*)
				if edit_field "$kind" "$idx" "$label"; then
					save_item
					notify-send "Bitwarden" "Saved"
				fi
				;;
			esac
			continue
			;;
		15) copy password "$pw" secret ;;
		16) copy username "$user" ;;
		17)
			[ -n "$totp_code" ] || fail "No TOTP for this entry"
			copy "TOTP code" "$totp_code" secret
			;;
		0)
			case "$kind" in
			type) type_login "$user" "$pw" ;;
			name) copy name "$(jq -r .name <<<"$item")" ;;
			user) copy username "$user" ;;
			password) copy password "$pw" secret ;;
			totp)
				[ -n "$totp_code" ] || fail "No TOTP for this entry"
				copy "TOTP code" "$totp_code" secret
				;;
			url)
				value=$(jq -r --argjson i "$idx" '.login.uris[$i].uri' <<<"$item")
				[[ "$value" == *://* ]] || value="https://$value"
				xdg-open "$value" >/dev/null 2>&1 &
				;;
			path | spath)
				secret=""
				[ "$kind" = spath ] && secret=secret
				copy "$label" "$(jq -r --arg p "$idx" 'getpath($p | split("."))' <<<"$item")" "$secret"
				;;
			field)
				value=$(jq -r --argjson i "$idx" '.fields[$i].value // ""' <<<"$item")
				secret=""
				[ "$(jq -r --argjson i "$idx" '.fields[$i].type' <<<"$item")" = 1 ] && secret=secret
				copy "$label" "$value" "$secret"
				;;
			notes) copy notes "$(jq -r '.notes // ""' <<<"$item")" ;;
			passkey)
				notify-send "Bitwarden" "Passkeys are used by the browser; Alt+e deletes this one"
				continue
				;;
			attach) open_attachment "$idx" ;;
			addattach)
				add_attachment
				continue
				;;
			show)
				[ "$show" = true ] && show=false || show=true
				continue
				;;
			edit)
				edit_entry
				continue
				;;
			delete)
				delete_item && exit 0
				continue
				;;
			back) return 0 ;;
			esac
			;;
		esac
		exit 0
	done
}

filter=""
while true; do
	unlocked=()
	locked=()
	while IFS=': ' read -r v state; do
		[ "$state" = unlocked ] && unlocked+=("$v") || locked+=("$v")
	done < <(bw-vault status)

	# Nothing set up yet: start the setup. Nothing unlocked: unlock one (ask which if several).
	if [ "${#unlocked[@]}" -eq 0 ]; then
		if [ "${#locked[@]}" -eq 0 ]; then
			bw-vault setup || exit 0
		elif [ "${#locked[@]}" -eq 1 ]; then
			bw-vault unlock "${locked[0]}" || exit 0
		else
			v=$(printf '%s\n' "${locked[@]}" "+ Add vault" | rofi -dmenu -i -no-custom -p "Unlock vault") || exit 0
			if [ "$v" = "+ Add vault" ]; then
				bw-vault setup || exit 0
			else
				bw-vault unlock "$v" || exit 0
			fi
		fi
		continue
	fi
	[[ " ${unlocked[*]} " == *" $filter "* ]] || filter=""

	# Each row: plain text (what search matches) + markup display (dimmed folder, user, vault).
	rows=()
	shown=()
	entry_vault=()
	entry_id=()
	entry_type=()
	for v in "${unlocked[@]}"; do
		[ -n "$filter" ] && [ "$v" != "$filter" ] && continue
		[ -s "$run/$v.rows" ] || refresh_cache "$v" || fail "Could not load vault '$v'"
		while IFS=$'\x1f' read -r id folder name user type; do
			entry_vault+=("$v")
			entry_id+=("$id")
			entry_type+=("$type")
			label=""
			[ $((${#unlocked[@]} + ${#locked[@]})) -gt 1 ] && label=$v
			rows+=("${folder:+$folder/}$name $user $label")
			shown+=("${folder:+<span alpha='55%'>$(esc "$folder")/</span>}$(esc "$name")${user:+<span alpha='55%'>  ·  $(esc "$user")</span>}${label:+<span alpha='40%' size='small'>    $(esc "$label")</span>}")
		done <"$run/$v.rows"
	done
	n=${#rows[@]}
	extras=("+ New entry" "⟳ Sync")
	for v in "${locked[@]}"; do extras+=("🔓 Unlock $v"); done
	extras+=("+ Add vault" "🔒 Lock all")

	# Same keys as rofi-rbw, plus Alt+e (edit) and Alt+v (vault filter).
	index=$({
		for i in "${!rows[@]}"; do printf '%s\0display\x1f%s\n' "${rows[$i]}" "${shown[$i]}"; done
		printf '%s\n' "${extras[@]}"
	} | rofi -dmenu -i -no-custom -markup-rows -p "${filter:+$filter ›}" -format i -mesg "$hints" \
			-kb-custom-1 Alt+1 -kb-custom-2 Alt+2 -kb-custom-3 Alt+3 -kb-custom-4 Alt+4 \
			-kb-custom-5 Alt+c -kb-custom-6 Alt+u -kb-custom-7 Alt+t -kb-custom-8 Alt+m \
			-kb-custom-9 Alt+s -kb-custom-10 Alt+e -kb-custom-11 Alt+v)
	key=$?
	[ "$key" -eq 0 ] || [ "$key" -ge 10 ] || exit 0

	case "$key" in
	18) # Alt+s: sync
		for v in "${unlocked[@]}"; do
			bw-vault "$v" sync >/dev/null && refresh_cache "$v"
		done
		notify-send "Bitwarden" "Synced"
		continue
		;;
	20) # Alt+v: all vaults -> each unlocked vault -> all
		next=""
		[ -z "$filter" ] && next=${unlocked[0]}
		for i in "${!unlocked[@]}"; do
			[ "${unlocked[$i]}" = "$filter" ] && next=${unlocked[$((i + 1))]:-}
		done
		filter=$next
		continue
		;;
	esac
	[ -z "$index" ] && exit 0

	if [ "$index" -ge "$n" ]; then
		case "${extras[$((index - n))]}" in
		"+ New entry")
			add_entry
			exit
			;;
		"⟳ Sync")
			for v in "${unlocked[@]}"; do
				bw-vault "$v" sync >/dev/null && refresh_cache "$v"
			done
			;;
		"🔓 Unlock "*) bw-vault unlock "${extras[$((index - n))]#🔓 Unlock }" ;;
		"+ Add vault") bw-vault setup ;;
		"🔒 Lock all")
			bw-vault lock
			notify-send "Bitwarden" "All vaults locked"
			exit
			;;
		esac
		continue
	fi

	vault=${entry_vault[$index]}
	id=${entry_id[$index]}

	case "$key" in
	0 | 17) # Enter, Alt+m: entry view
		view_entry "$id"
		continue
		;;
	19) # Alt+e: whole entry in the editor, then back to the list
		edit_entry "$id"
		continue
		;;
	13 | 16) # Alt+4 type TOTP, Alt+t copy TOTP
		totp=$(bv get totp "$id" 2>/dev/null) || fail "No TOTP for this entry"
		if [ "$key" -eq 13 ]; then
			sleep 0.3
			wtype -- "$totp"
		else
			copy "TOTP code" "$totp" secret
		fi
		;;
	*) # Alt+1/2/3 type, Alt+c/u copy
		item=$(bv get item "$id") || fail "Could not load entry"
		user=$(jq -r '.login.username // ""' <<<"$item")
		pw=$(jq -r '.login.password // ""' <<<"$item")
		case "$key" in
		10) type_login "$user" "$pw" ;;
		11) sleep 0.3 && wtype -- "$user" ;;
		12) type_login "" "$pw" ;;
		14) copy password "$pw" secret ;;
		15) copy username "$user" ;;
		esac
		;;
	esac
	exit 0
done
