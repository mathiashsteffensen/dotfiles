# Colors
RED='\033[0;31m'
NO_COLOR='\033[0m'

error() {
	echo -e "${RED}ERROR:${NO_COLOR} $1"
}

print() {
	echo "$@"
	echo ""
}

# Make new directory and change to it
new_dir() {
	mkdir -p "$1" && cd "$1"
}

# Function to kill a process running on a particular port
kill_port() {
	local port="${1:-}"
	[[ -n "$port" ]] || return 2
	local pids
	pids="$(lsof -t -i:"$port" 2>/dev/null)" || return 0
	[[ -n "$pids" ]] && kill -9 $pids
}

# Kill processes by name regex
kill_grep() {
	local pattern="${1:-}"
	[[ -n "$pattern" ]] || return 2
	local pids
	pids="$(pgrep "$pattern" 2>/dev/null)" || return 0
	[[ -n "$pids" ]] && kill -9 $pids
}

# Run a command after a process matching a full-command-line regex exits.
after() (
	if [[ $# -ne 2 || -z "$1" || -z "$2" ]]; then
		printf 'Usage: after <pattern> <command>\n' >&2
		return 2
	fi

	trap 'exit 130' INT
	trap 'exit 143' TERM

	local pattern="$1" next_command="$2"
	local pids status pid selected self_pid
	self_pid=$(exec /bin/bash -c 'printf "%s" "$PPID"')
	local -a candidates=()

	pids=$(pgrep -f -- "$pattern") || {
		status=$?
		if [[ $status -eq 1 ]]; then
			printf 'after: no process matches %s\n' "$pattern" >&2
		fi
		return "$status"
	}

	while IFS= read -r pid; do
		# Do not wait for this shell or the subshell running this function.
		[[ "$pid" == "$$" || "$pid" == "$self_pid" ]] && continue
		# Linux pgrep -l prints only the process name, so take the command line from ps.
		candidates+=("$pid $(ps -o args= -p "$pid")")
	done <<< "$pids"

	if [[ ${#candidates[@]} -eq 0 ]]; then
		printf 'after: no process matches %s\n' "$pattern" >&2
		return 1
	elif [[ ${#candidates[@]} -eq 1 ]]; then
		selected=${candidates[0]}
	else
		if ! command -v gum >/dev/null 2>&1; then
			printf 'after: multiple matches; install Gum to select a process\n' >&2
			return 1
		fi
		selected=$(gum choose "${candidates[@]}") || return $?
		[[ -n "$selected" ]] || return 1
	fi

	pid=${selected%% *}
	printf 'Waiting for %s\n' "$selected"
	while kill -0 "$pid" 2>/dev/null; do
		sleep 2 || return $?
	done

	eval "$next_command"
)

# Execute a command in each immediate subdirectory
each-dir() {
	local dir_name="$1"
	shift
	for directory in "./$dir_name"/*/; do
	  [[ -d "$directory" ]] || continue
	  print "In $directory"
	  ( cd "$directory" && echo-exec "$@" )
	done
}

# Execute a command for each file matching the pattern
each-file() {
	local pattern="$1"
	shift
	for file in ./$pattern; do
	  [[ -f "$file" ]] || continue
	  print "In $file"
	  ( echo-exec "$@" "$file" )
	done
}

# INTERNAL: Build a command string for concurrently that sources bash_profile.
bashify() {
	printf '/bin/bash -lc %q' "source ~/.bash_profile && $1"
}

# Run two commands concurrently
concurrently() {
	local command_1
	local command_2
	command_1="$(bashify "$1")"
	command_2="$(bashify "$2")"
	print-exec npx concurrently "$command_1" "$command_2"
}

print-exec() {
	print "$@"
	"$@"
}

echo-exec() {
	echo "$@"
	"$@"
}

# Start a disposable linux Docker container with pwd volume mount
linux() {
	local docker_args=${4:-""}
	local container_name=${3:-"linuxdev"}
	local base_image=${2:-"ubuntu:latest"}
	local start_cmd=${1:-"bash"}
	print "Starting Docker container - image='$base_image' cmd='$start_cmd' name='$container_name'"
	docker stop "$container_name" >/dev/null 2>&1 || true
	docker rm "$container_name" >/dev/null 2>&1 || true
	docker run -it --name="$container_name" $docker_args -v="$(pwd)":/app --net=host "$base_image" /bin/bash -c "apt-get update -y && cd app && $start_cmd"
}

# Start a linux Docker container with rbenv & Ruby installed
linux-rb() {
	linux "${1:-bash}" "ruby:3.2.4" "linuxdev-rb"
}

# Start a Docker container with the Docker socket mounted
linux-docker() {
	linux "apt-get install curl -y && curl -fsSL https://get.docker.com | sh && ${1:-bash}" "ubuntu:latest" "linuxdev-docker" "-v /var/run/docker.sock:/var/run/docker.sock"
}

# Start a Postgres Docker container
linux-pg() {
	linux "${1:-bash}" "postgres:14.2" "linuxdev-pg"
}

# Use a specific Ruby version for this bash session
ruby-use() {
	export RBENV_VERSION=$1
}

# Shut down simulators (iOS and Android)
kill-simulators() {
	# iOS
	xcrun simctl shutdown all
	# Android
	for ((PORT=5550; PORT<=5584; PORT+=2)); do
	    adb -s emulator-$PORT emu kill &> /dev/null
	done
}

# Deep clean docker system resources
docker-clean() {
	docker system prune --all --force --volumes
}

# Clean macOS DNS cache
dns-cache-clean() {
	sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
}

# Watch a directory and run a command on changes
watch-dir() {
	fswatch -xrt . | xargs -n1 -I{} "$@"
}

watch-http-status() {
    uri="$1"

    while true;
    do
        status=$(curl -sS -L -o /dev/null -w '%{http_code}' "$uri")
        printf '%s %s\n' "$uri" "$status"
        sleep 2
    done
}

commit() {
    command -v gum >/dev/null 2>&1 || go install charm.land/gum/v2@latest

    if [ -z "$(git status -s -uno | grep -v '^ ' | awk '{print $2}')" ]; then
        gum confirm "Stage all?" && git add .
    fi

    TYPE=$(gum choose "fix" "feat" "docs" "style" "refactor" "test" "chore" "revert")
    SCOPE=$(gum input --placeholder "scope")

    # Since the scope is optional, wrap it in parentheses if it has a value.
    test -n "$SCOPE" && SCOPE="($SCOPE)"

    # Pre-populate the input with the type(scope): so that the user may change it
    SUMMARY=$(gum input --value "$TYPE$SCOPE: " --placeholder "Summary of this change")
    DESCRIPTION=$(gum write --placeholder "Details of this change")

    # Commit these changes if user confirms
    gum confirm "Commit changes?" && git commit -m "$SUMMARY" -m "$DESCRIPTION"
}

# Generate a new Ed25519 SSH key in ~/.ssh, add it to ssh-agent, and copy the public key
new-ssh-key() {
	if [[ $# -lt 1 || $# -gt 2 || -z "$1" || "$1" == -* ]]; then
		printf 'Usage: new-ssh-key <name> [comment]\n' >&2
		return 2
	fi

	local name="$1"
	local comment="${2:-$name}"
	if [[ "$name" == */* || "$name" == "." || "$name" == ".." ]]; then
		printf 'new-ssh-key: name must be a filename under ~/.ssh: %s\n' "$name" >&2
		return 2
	fi

	local key_path="$HOME/.ssh/$name"
	if [[ -e "$key_path" || -L "$key_path" || -e "${key_path}.pub" || -L "${key_path}.pub" ]]; then
		printf 'new-ssh-key: key already exists at %s\n' "$key_path" >&2
		return 1
	fi

	[[ -d "$HOME/.ssh" ]] || mkdir -m 700 "$HOME/.ssh" || return
	ssh-keygen -t ed25519 -f "$key_path" -C "$comment" || return

	local add_status=0
	if [[ "$OSTYPE" == darwin* ]]; then
		/usr/bin/ssh-add --apple-use-keychain "$key_path" || add_status=$?
	else
		ssh-add "$key_path" || add_status=$?
	fi

	if command -v pbcopy >/dev/null 2>&1 && pbcopy < "${key_path}.pub" 2>/dev/null; then
		printf '\nPublic key (copied to clipboard):\n'
	else
		printf '\nPublic key (%s.pub):\n' "$key_path"
	fi
	cat "${key_path}.pub"

	return "$add_status"
}
