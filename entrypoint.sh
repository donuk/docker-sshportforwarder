#!/bin/sh
set -eu

KEY_DIR=/tmp/sshportforwarder
KEY_FILE="$KEY_DIR/id_rsa"
KNOWN_HOSTS_FILE="$KEY_DIR/known_hosts"

fail() {
    echo "sshportforwarder: $*" >&2
    exit 1
}

is_port() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

write_secret_file() {
    target=$1
    content=$2
    (umask 077; printf '%s\n' "$content" > "$target")
}

main() {
    [ -n "${SSH_HOST:-}" ] || fail "SSH_HOST is required (SSH server hostname)"
    [ -n "${SSH_USER:-}" ] || fail "SSH_USER is required (SSH server username)"
    [ -n "${SSH_KEY:-}" ] || fail "SSH_KEY is required (private key contents)"

    ssh_port=${SSH_PORT:-22}
    is_port "$ssh_port" || fail "SSH_PORT must be a number between 1 and 65535"

    bind_address=${FORWARD_BIND_ADDRESS:-0.0.0.0}

    healthcheck_host=${HEALTHCHECK_HOST:-example.com}
    healthcheck_port=${HEALTHCHECK_PORT:-80}
    healthcheck_local_port=${HEALTHCHECK_LOCAL_PORT:-1080}
    [ -n "$healthcheck_host" ] || fail "HEALTHCHECK_HOST must not be empty"
    is_port "$healthcheck_port" || fail "HEALTHCHECK_PORT must be a number between 1 and 65535"
    is_port "$healthcheck_local_port" || fail "HEALTHCHECK_LOCAL_PORT must be a number between 1 and 65535"

    port_mappings=$(env | grep '^PORT_' || true)
    [ -n "$port_mappings" ] || fail "no port mappings found; set e.g. PORT_5432=database.example.com:5432"

    mkdir -p "$KEY_DIR"
    case "$SSH_KEY" in
        *'\n'*) (umask 077; printf '%b\n' "$SSH_KEY" > "$KEY_FILE") ;;
        *) write_secret_file "$KEY_FILE" "$SSH_KEY" ;;
    esac
    chmod 600 "$KEY_FILE"

    if [ -n "${SSH_KNOWN_HOSTS:-}" ]; then
        write_secret_file "$KNOWN_HOSTS_FILE" "$SSH_KNOWN_HOSTS"
    else
        (umask 077; : > "$KNOWN_HOSTS_FILE")
    fi

    strict_host_key_checking=${SSH_STRICT_HOST_KEY_CHECKING:-}
    if [ -z "$strict_host_key_checking" ]; then
        if [ -n "${SSH_KNOWN_HOSTS:-}" ]; then
            strict_host_key_checking=yes
        else
            strict_host_key_checking=accept-new
        fi
    fi

    set -- \
        -o BatchMode=yes \
        -o ExitOnForwardFailure=yes \
        -o GatewayPorts=yes \
        -o LogLevel=ERROR \
        -o ServerAliveCountMax=3 \
        -o ServerAliveInterval=30 \
        -o StrictHostKeyChecking="$strict_host_key_checking" \
        -o UserKnownHostsFile="$KNOWN_HOSTS_FILE" \
        -i "$KEY_FILE" \
        -p "$ssh_port" \
        -N

    while IFS= read -r mapping; do
        [ -n "$mapping" ] || continue
        name=${mapping%%=*}
        value=${mapping#*=}
        local_port=${name#PORT_}
        is_port "$local_port" || fail "invalid local port in $name"
        if [ "$local_port" = "$healthcheck_local_port" ]; then
            fail "$name collides with HEALTHCHECK_LOCAL_PORT=$healthcheck_local_port"
        fi

        case "$value" in
            *:*) remote_host=${value%:*} ; remote_port=${value##*:} ;;
            *) remote_host=$value ; remote_port=$local_port ;;
        esac
        [ -n "$remote_host" ] || fail "missing remote host in $name"
        is_port "$remote_port" || fail "invalid remote port in $name"

        set -- "$@" -L "$bind_address:$local_port:$remote_host:$remote_port"
    done <<EOF
$port_mappings
EOF

    set -- "$@" -L "127.0.0.1:$healthcheck_local_port:$healthcheck_host:$healthcheck_port"

    exec ssh "$@" "$SSH_USER@$SSH_HOST"
}

main
