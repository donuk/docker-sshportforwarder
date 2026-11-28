#!/bin/sh
set -eu

BIN_DIR=$(mktemp -d)
SSH_ARGS_FILE="$BIN_DIR/ssh-args"
export SSH_ARGS_FILE
export PATH="$BIN_DIR:$PATH"

cat > "$BIN_DIR/ssh" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" > "$SSH_ARGS_FILE"
STUB
chmod +x "$BIN_DIR/ssh"

assert_contains() {
    if grep -qF -- "$1" "$SSH_ARGS_FILE"; then
        echo "ok - $2"
    else
        echo "not ok - $2" >&2
        exit 1
    fi
}

export SSH_HOST=bastion.example.com
export SSH_USER=don
export SSH_KEY=test-key
export PORT_5432=db.internal:5432

/entrypoint.sh
assert_contains '-L 0.0.0.0:5432:db.internal:5432' 'remote port from mapping is forwarded'
assert_contains 'don@bastion.example.com' 'destination is passed to ssh'
assert_contains '-N' 'no remote command is requested'
assert_contains '-L 127.0.0.1:1080:example.com:80' 'default healthcheck forward is added'
[ "$(stat -c %a /tmp/sshportforwarder/id_rsa)" = 600 ] || {
    echo "not ok - private key is only readable by its owner" >&2
    exit 1
}
echo 'ok - private key permissions'

export SSH_PORT=2222
export FORWARD_BIND_ADDRESS=127.0.0.1
export HEALTHCHECK_HOST=health.internal
export HEALTHCHECK_PORT=5432
export HEALTHCHECK_LOCAL_PORT=11111
export PORT_8080=example.com
unset PORT_5432
SSH_KEY='line one\nline two' /entrypoint.sh
assert_contains '-p 2222' 'SSH_PORT is used'
assert_contains '-L 127.0.0.1:8080:example.com:8080' 'remote port defaults to local port'
assert_contains '-L 127.0.0.1:11111:health.internal:5432' 'healthcheck host and port are overridable'
[ "$(wc -l < /tmp/sshportforwarder/id_rsa)" -eq 2 ] || {
    echo "not ok - literal \\n separators in SSH_KEY are expanded" >&2
    exit 1
}
echo 'ok - literal \n separators in SSH_KEY are expanded'

if PORT_8080=example.com:not-a-port /entrypoint.sh 2>/dev/null; then
    echo 'not ok - invalid remote port is rejected' >&2
    exit 1
fi
echo 'ok - invalid remote port is rejected'

if PORT_11111=example.com:80 /entrypoint.sh 2>/dev/null; then
    echo 'not ok - port mapping colliding with healthcheck listener is rejected' >&2
    exit 1
fi
echo 'ok - port mapping colliding with healthcheck listener is rejected'

if env -u PORT_8080 /entrypoint.sh 2>/dev/null; then
    echo 'not ok - missing port mappings are rejected' >&2
    exit 1
fi
echo 'ok - missing port mappings are rejected'
