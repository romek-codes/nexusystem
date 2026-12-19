#!/usr/bin/env bash
# Run the official Bitwarden CLI (bw) against one of several vaults, with an unlock
# that survives between calls, like an agent:
# - every vault has its own bw data dir (~/.local/share/bitwarden-vault/<vault>); a vault
#   exists once `setup` logged it in
# - the session key of an unlocked vault sits in $XDG_RUNTIME_DIR/bitwarden-vault/<vault>.session
#   (RAM only, 0600); every use refreshes it, `lock-idle` locks vaults unused for BW_VAULT_IDLE_MIN
# - while unlocked, a `bw serve` per vault (started unlocked from the session key) listens on
#   <vault>.sock in the same 0700 dir (Unix socket, no TCP port), so common commands skip bw's
#   1-2 s Node start. Anything it can't answer runs on the bw CLI, with serve stopped meanwhile:
#   both share the vault's data dir, and writing it from two processes corrupts it.
#
# Usage:
#   bw-vault <vault> <bw args...>   run bw on an unlocked vault; exit 3 if locked (never prompts)
#                                   edit/create read plain JSON on stdin (no `bw encode`)
#   bw-vault setup                  add a vault in rofi: name, server, email, master password
#   bw-vault unlock <vault>         ask the master password in rofi, then sync
#   bw-vault lock [vault]           lock one vault, or all
#   bw-vault lock-idle              lock vaults idle for BW_VAULT_IDLE_MIN minutes (timer)
#   bw-vault unlocked <vault>       exit 0 if unlocked
#   bw-vault remove <vault>         log out and delete the vault's local data
#   bw-vault vaults                 list vault names
#   bw-vault status                 list vaults and whether they are unlocked

idle_min=${BW_VAULT_IDLE_MIN:-60}
data_root="$HOME/.local/share/bitwarden-vault"
run="${XDG_RUNTIME_DIR:?}/bitwarden-vault"
(umask 077 && mkdir -p "$run" "$data_root")
reserved=" setup unlock lock lock-idle unlocked remove vaults status "
# BW_VAULT_DEBUG=<file>: log bw serve output and every CLI fallback there.
debug_log=${BW_VAULT_DEBUG:-/dev/null}

vaults() { find "$data_root" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort; }

valid() {
	[ -n "$1" ] && [ -d "$data_root/$1" ] || {
		echo "bw-vault: unknown vault '$1' (known: $(vaults | xargs))" >&2
		exit 2
	}
}

# bw for one vault, without a session.
bwv() {
	local vault=$1
	shift
	BITWARDENCLI_APPDATA_DIR="$data_root/$vault" bw "$@"
}

# --- bw serve on a Unix socket ---------------------------------------------------------

# Request to a vault's bw serve: $1 vault, $2 method, $3 path, rest = curl args. Prints the body.
api() {
	local vault=$1 method=$2 path=$3
	shift 3
	curl -sS --max-time 120 --unix-socket "$run/$vault.sock" -X "$method" "http://localhost:8087$path" "$@"
}

serving() {
	[ -S "$run/$1.sock" ] && kill -0 "$(cat "$run/$1.serve.pid" 2>/dev/null)" 2>/dev/null && return 0
	[ -e "$run/$1.serve.pid" ] && echo "$(date +%T) serve for $1 not running" >>"$debug_log"
	rm -f "$run/$1.sock" "$run/$1.serve.pid" # died (crash, kill): drop the stale socket
	return 1
}

stop_serve() {
	local pid
	pid=$(cat "$run/$1.serve.pid" 2>/dev/null)
	[ -n "$pid" ] && kill "$pid" 2>/dev/null
	rm -f "$run/$1.serve.pid" "$run/$1.sock"
}

# Start bw serve for an unlocked vault, unlocked from its session key (socket private via
# umask). One starter at a time (picker and MCP may race). A failed start is remembered until
# the next unlock, so a broken serve costs one try, not every command.
start_serve() {
	[ -s "$run/$1.session" ] && [ ! -e "$run/$1.noserve" ] || return 1
	(
		flock 9
		serving "$1" && exit 0
		umask 077
		BW_SESSION=$(<"$run/$1.session") BITWARDENCLI_APPDATA_DIR="$data_root/$1" \
			bw serve --hostname "unix://$run/$1.sock" </dev/null >>"$debug_log" 2>&1 &
		echo $! >"$run/$1.serve.pid"
		for _ in $(seq 60); do
			[ -S "$run/$1.sock" ] && api "$1" GET /status >/dev/null 2>&1 && exit 0
			sleep 0.2
		done
		exit 1
	) 9>"$run/$1.lock" && return 0
	echo "$(date +%T) serve for $1 did not start" >>"$debug_log"
	stop_serve "$1"
	touch "$run/$1.noserve"
	return 1
}

# Answer a bw command through bw serve. Returns 99 if this command isn't mapped (use the CLI).
serve_cmd() {
	local vault=$1 out query="" code
	shift
	call() {
		out=$("$@") && return 0
		echo "$(date +%T) socket call failed ($?): $*" >>"$debug_log"
		stop_serve "$vault"
		return 99
	}
	# bw serve doesn't always update its own item list after a write (a new item can stay
	# missing until a sync): re-sync after every successful write.
	resync() { api "$vault" POST /sync >/dev/null 2>&1; }
	# JSON body from $body (read once by the caller), through a pipe only.
	with_body() { printf '%s' "$body" | api "$@"; }
	# Print $1 (jq path) from a successful reply, else bw's message on stderr.
	reply() {
		if jq -e '.success == true' <<<"$out" >/dev/null 2>&1; then
			[ -n "$1" ] && jq -r "$1" <<<"$out"
			return 0
		fi
		# serve restarted without unlock: let the CLI (session key) answer instead
		if [[ "$out" == *"is locked"* || "$out" == *"not logged in"* ]]; then
			stop_serve "$vault"
			return 99
		fi
		jq -r '.message // empty' <<<"$out" >&2 2>/dev/null || printf '%s\n' "$out" >&2
		return 1
	}
	case "$1 $2" in
	"list items")
		if [ $# -eq 4 ] && [ "$3" = --folderid ]; then
			query="?folderid=$4"
		elif [ $# -ne 2 ]; then
			return 99
		fi
		call api "$vault" GET "/list/object/items$query" && reply '.data.data'
		;;
	"list folders")
		[ $# -eq 2 ] || return 99
		call api "$vault" GET /list/object/folders && reply '.data.data'
		;;
	"get item")
		call api "$vault" GET "/object/item/$3" && reply '.data'
		;;
	"get totp")
		call api "$vault" GET "/object/totp/$3" && reply '.data.data'
		;;
	"edit item")
		call with_body "$vault" PUT "/object/item/$3" -H 'Content-Type: application/json' --data-binary @- && reply '.data' && resync
		;;
	"create item")
		call with_body "$vault" POST /object/item -H 'Content-Type: application/json' --data-binary @- && reply '.data' && resync
		;;
	"delete item")
		[ $# -eq 3 ] || return 99
		call api "$vault" DELETE "/object/item/$3" && reply '' && resync
		;;
	"create attachment") # create attachment --file F --itemid ID
		[ $# -eq 6 ] && [ "$3" = --file ] && [ "$5" = --itemid ] || return 99
		call api "$vault" POST "/attachment?itemid=$6" -F "file=@$4" && reply '.data' && resync
		;;
	"get attachment") # get attachment ATT --itemid ID --output PATH
		[ $# -eq 7 ] && [ "$4" = --itemid ] && [ "$6" = --output ] || return 99
		code=$(api "$vault" GET "/object/attachment/$3?itemid=$5" -o "$7" -w '%{http_code}') || {
			stop_serve "$vault"
			return 99
		}
		[ "$code" = 200 ] && return 0
		out=$(cat "$7")
		rm -f "$7"
		reply ''
		;;
	"delete attachment") # delete attachment ATT --itemid ID
		[ $# -eq 5 ] && [ "$4" = --itemid ] || return 99
		call api "$vault" DELETE "/object/attachment/$3?itemid=$5" && reply '' && resync
		;;
	"generate -ulns")
		[ $# -eq 4 ] && [ "$3" = --length ] || return 99
		call api "$vault" GET "/generate?uppercase&lowercase&number&special&length=$4" && reply '.data.data'
		;;
	"sync "*)
		call api "$vault" POST /sync && reply ''
		;;
	*) return 99 ;;
	esac
}

# ----------------------------------------------------------------------------------------

lock() {
	stop_serve "$1"
	rm -f "$run/$1.session" "$run/$1.rows" "$run/$1.list" "$run/$1.noserve"
	bwv "$1" lock >/dev/null 2>&1
}

# Unlock with the master password ($2). Prints the session key; returns 1 on a wrong password.
unlock_vault() {
	BW_PASSWORD=$2 bwv "$1" unlock --raw --passwordenv BW_PASSWORD 2>/dev/null
}

# Store the session key, start bw serve from it, sync.
save_session() {
	(umask 077 && printf '%s' "$2" >"$run/$1.session")
	rm -f "$run/$1.noserve"
	if start_serve "$1"; then
		api "$1" POST /sync >/dev/null
	else
		BW_SESSION=$2 bwv "$1" sync >/dev/null
	fi
}

# The rofi theme hides the prompt text, but these prompts are questions: show it.
rofi() {
	clear_busy
	command rofi -theme-str 'inputbar { children: [prompt, entry]; spacing: 16px; } prompt { font: inherit; text-color: @fg2; vertical-align: 0.5; } entry { placeholder: ""; }' "$@"
}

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

# Master password prompt; $2 = optional message (e.g. "wrong password").
ask_master() {
	if [ -n "$2" ]; then
		rofi -dmenu -password -p "$1" -l 0 -mesg "$2"
	else
		rofi -dmenu -password -p "$1" -l 0
	fi
}

notify_fail() {
	notify-send "Bitwarden" "$1" -i dialog-error
	exit 1
}

setup() {
	local name server email master out msg="" err method methods code tfa hint try
	name=$(rofi -dmenu -p "New vault name (e.g. work, personal)" -l 0 \
		-mesg "Set up a Bitwarden vault: name, server, email, master password") || exit 1
	[[ "$name" =~ ^[a-z0-9_-]+$ ]] || notify_fail "Vault name: lowercase letters, digits, - and _ only"
	[[ "$reserved" == *" $name "* ]] && notify_fail "'$name' is a bw-vault command, pick another name"
	[ -d "$data_root/$name" ] && notify_fail "Vault '$name' already exists"

	server=$(printf 'bitwarden.com\nbitwarden.eu\n' |
		rofi -dmenu -i -p "Server (pick, or type your own https:// URL)") || exit 1
	case "$server" in
	bitwarden.com) server=https://vault.bitwarden.com ;;
	bitwarden.eu) server=https://vault.bitwarden.eu ;;
	https://*) ;;
	*) notify_fail "Server must be bitwarden.com, bitwarden.eu or an https:// URL" ;;
	esac
	email=$(rofi -dmenu -p "Email" -l 0) || exit 1
	[ -z "$email" ] && exit 1

	mkdir -p "$data_root/$name"
	err="$run/$name.setup-err"
	# Remove the half set up vault on any failure below. Expanded now: $name is local and
	# empty by the time the EXIT trap runs (it would remove every vault). Name is [a-z0-9_-].
	# shellcheck disable=SC2064
	trap "clear_busy; rm -f '$err'; [ -s '$run/$name.session' ] || rm -rf '$data_root/$name'" EXIT
	bwv "$name" config server "$server" >/dev/null || notify_fail "Could not set server $server"

	# Master password: 3 tries, like rbw. stdout is the session key only; bw messages go to $err.
	hint=""
	for try in 1 2 3; do
		master=$(ask_master "Master password" "$hint") || exit 1
		[ -z "$master" ] && exit 1
		busy "Logging in…"
		out=$(BW_PASSWORD=$master bwv "$name" login "$email" --passwordenv BW_PASSWORD --raw --nointeraction 2>"$err") && break
		out=""
		msg=$(<"$err")
		[[ "$msg" == *"nvalid master password"* ]] || break
		hint="Wrong master password, try again ($try of 3)"
	done
	[ -z "$out" ] && [[ "$msg" == *"nvalid master password"* ]] && notify_fail "Wrong master password, vault '$name' not set up"
	if [ -z "$out" ]; then
		if [[ "$msg" == *[Tt]wo-step* || "$msg" == *[Tt]wo-factor* || "$msg" == *"Code is required"* ]]; then
			# The first attempt already sent the email code (email method); don't request another.
			# bw needs the method with the code: a long code is a YubiKey OTP, otherwise try
			# authenticator app, then email.
			hint="Code from your authenticator app, email or YubiKey"
			for _ in 1 2 3; do
				code=$(rofi -dmenu -p "Two-step code" -l 0 -mesg "$hint") || exit 1
				[ -z "$code" ] && continue
				methods="0 1"
				[ "${#code}" -gt 8 ] && methods=3
				busy "Checking code…"
				for method in $methods; do
					out=$(BW_PASSWORD=$master bwv "$name" login "$email" --passwordenv BW_PASSWORD \
						--method "$method" --code "$code" --raw --nointeraction 2>"$err") && tfa=ok && break 2
				done
				hint="Code was wrong or expired, use the newest one"
			done
			msg=$(<"$err")
		fi
		if [ "$tfa" != ok ]; then
			# Anything rofi can't answer (new device check, captcha): finish in a terminal.
			choice=$(printf 'Continue in terminal\nCancel\n' |
				rofi -dmenu -i -no-custom -p "Login failed" -mesg "$(printf '%s' "$msg" | tail -n 3)") || exit 1
			[ "$choice" = "Continue in terminal" ] || exit 1
			# Master password via the environment (not argv): only the extra check is asked there.
			BW_PASSWORD=$master foot --app-id=bw-vault-setup -e env BITWARDENCLI_APPDATA_DIR="$data_root/$name" \
				sh -c 'bw login "$1" --passwordenv BW_PASSWORD || { printf "\nLogin failed. Enter to close"; read -r _; }' _ "$email"
			[ "$(bwv "$name" status | jq -r .status)" = unauthenticated ] && notify_fail "Vault '$name' not set up"
			out=$(BW_PASSWORD=$master bwv "$name" unlock --raw --passwordenv BW_PASSWORD 2>/dev/null) ||
				notify_fail "Unlock of '$name' failed"
		fi
	fi
	[ -n "$out" ] || notify_fail "Login of '$name' returned no session key"
	busy "Starting vault…"
	save_session "$name" "$out"
	notify-send "Bitwarden" "Vault '$name' is set up and unlocked"
}

case "$1" in
setup) setup ;;
unlock)
	valid "$2"
	# 3 tries, like rbw.
	hint=""
	for try in 1 2 3; do
		master=$(ask_master "Master password ($2)" "$hint") || exit 1
		[ -z "$master" ] && exit 1
		busy "Unlocking $2…"
		session=$(unlock_vault "$2" "$master") && [ -n "$session" ] && break
		session=""
		hint="Wrong master password, try again ($try of 3)"
	done
	[ -n "$session" ] || notify_fail "Unlock of '$2' failed: wrong master password"
	save_session "$2" "$session"
	;;
lock)
	if [ -n "$2" ]; then
		valid "$2"
		lock "$2"
	else
		for v in $(vaults); do lock "$v"; done
	fi
	;;
lock-idle)
	for v in $(vaults); do
		[ -n "$(find "$run" -maxdepth 1 -name "$v.session" -mmin +"$idle_min")" ] && lock "$v"
	done
	;;
unlocked)
	valid "$2"
	[ -s "$run/$2.session" ]
	;;
remove)
	valid "$2"
	lock "$2"
	bwv "$2" logout >/dev/null 2>&1
	rm -rf "${data_root:?}/$2"
	;;
vaults) vaults ;;
status)
	for v in $(vaults); do
		[ -s "$run/$v.session" ] && echo "$v: unlocked" || echo "$v: locked"
	done
	;;
"" | -h | --help)
	sed -n '2,/^$/s/^# \{0,1\}//p' "$0"
	;;
*)
	valid "$1"
	[ -s "$run/$1.session" ] || exit 3
	touch "$run/$1.session"
	vault=$1
	shift
	body=""
	case "$1 $2" in "edit item" | "create item" | "edit folder" | "create folder") body=$(cat) ;; esac
	if serving "$vault" || start_serve "$vault"; then
		serve_cmd "$vault" "$@"
		rc=$?
		[ "$rc" -ne 99 ] && exit "$rc"
	fi
	restart=""
	serving "$vault" && restart=1 && stop_serve "$vault"
	trap '[ -n "$restart" ] && start_serve "$vault"; clear_busy' EXIT
	# CLI fallback. edit/create take plain JSON on stdin here; the CLI wants it base64 encoded.
	echo "$(date +%T) CLI fallback: $vault $*" >>"$debug_log"
	case "$1 $2" in
	"edit item" | "create item" | "edit folder" | "create folder")
		printf '%s' "$body" | base64 -w0 | BW_SESSION=$(<"$run/$vault.session") bwv "$vault" "$@"
		;;
	*) BW_SESSION=$(<"$run/$vault.session") bwv "$vault" "$@" ;;
	esac
	;;
esac
