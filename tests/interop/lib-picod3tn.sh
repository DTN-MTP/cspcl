#!/bin/bash
#
# lib-picod3tn.sh - Helpers for the picoD3TN interop tests (sourced)
#
# NODE is where a picoD3TN node runs. PICOD3TN_BACKEND says how to reach it:
#   docker (default)  NODE is a container. aapctl runs in it, and the
#                     container sets AAPCTL_CONNECT.
#   ssh               NODE is an ssh host, e.g. a board (tests/hil). Commands
#                     run in PICOD3TN_SSH_DIR (relative to the remote home)
#                     after sourcing its env.sh, which puts picod3tn and
#                     aapctl on PATH and sets AAPCTL_CONNECT. The node logs
#                     to node.log there.
#

PICOD3TN_BACKEND=${PICOD3TN_BACKEND:-docker}
PICOD3TN_SSH_DIR=${PICOD3TN_SSH_DIR:-cspcl-ci/current}

# picod3tn_exec NODE COMMAND [ARG...]
# Runs COMMAND on NODE, in the foreground.
picod3tn_exec() {
    local node=$1
    shift
    if [ "$PICOD3TN_BACKEND" = "ssh" ]; then
        # Quoted here, run by the remote shell.
        # shellcheck disable=SC2029
        ssh -n -o BatchMode=yes "$node" \
            "cd ${PICOD3TN_SSH_DIR} && . ./env.sh && $(printf '%q ' "$@")"
    else
        docker exec "$node" "$@"
    fi
}

# picod3tn_exec_bg NODE COMMAND [ARG...]
# Starts COMMAND on NODE in the background and returns at once. Over ssh,
# only COMMAND is backgrounded, with its output detached, so ssh does not
# wait for it.
picod3tn_exec_bg() {
    local node=$1
    shift
    if [ "$PICOD3TN_BACKEND" = "ssh" ]; then
        # shellcheck disable=SC2029
        ssh -n -o BatchMode=yes "$node" \
            "cd ${PICOD3TN_SSH_DIR} && . ./env.sh && { nohup $(printf '%q ' "$@") > /dev/null 2>&1 < /dev/null & }"
    else
        docker exec -d "$node" "$@"
    fi
}

# picod3tn_logs NODE [SINCE]
# Prints the node's log. SINCE (a docker logs timestamp) skips the lines
# logged before it, e.g. before a restart. The ssh backend ignores SINCE and
# prints the whole node.log.
picod3tn_logs() {
    local node=$1 since=${2:-0}
    if [ "$PICOD3TN_BACKEND" = "ssh" ]; then
        picod3tn_exec "$node" cat node.log 2>&1
    else
        docker logs --since "$since" "$node" 2>&1
    fi
}

# picod3tn_wait_ready NODE TIMEOUT [SINCE]
# Waits until the node's cspcl link is open. SINCE: see picod3tn_logs.
picod3tn_wait_ready() {
    local node=$1 timeout=$2 since=${3:-0} i
    for ((i=1; i<=timeout; i++)); do
        if picod3tn_logs "$node" "$since" | grep -q "cspcl link open as CSP"; then
            return 0
        fi
        sleep 1
    done
    return 1
}

# picod3tn_route NODE NODE_ID PEER_NODE_ID CLA_ADDR
# Adds a FIB entry: PEER_NODE_ID is reached via CLA_ADDR (e.g. cspcl:6:10).
picod3tn_route() {
    local node=$1 node_id=$2 peer=$3 cla_addr=$4
    picod3tn_exec "$node" aapctl configure "${node_id}admin" "$peer" "$cla_addr" LINK_STATUS_UP
}

# picod3tn_listen NODE EID LOG [SECONDS]
# Registers EID and writes the bundles it receives to LOG, in the background.
picod3tn_listen() {
    local node=$1 eid=$2 log=$3 seconds=${4:-90}
    picod3tn_exec "$node" rm -f "$log"
    picod3tn_exec_bg "$node" sh -c "timeout ${seconds} aapctl listen '${eid}' > '${log}' 2>&1"
}

# picod3tn_stop_listeners NODE
# Stops the aapctl listeners started by picod3tn_listen. A listener left
# running keeps its agent ID registered, and receives the next test's bundles.
picod3tn_stop_listeners() {
    local node=$1
    picod3tn_exec "$node" sh -c 'pkill -f "^aapctl listen " || true' > /dev/null 2>&1 || true
}

# picod3tn_send NODE SRC_EID DST_EID MESSAGE
picod3tn_send() {
    local node=$1 src=$2 dst=$3 message=$4
    picod3tn_exec "$node" aapctl send "$src" "$dst" "$message"
}

# picod3tn_received NODE LOG MESSAGE
# aapctl prints each bundle as a pretty Debug struct, with the payload as a
# list of bytes. Succeeds if LOG holds a bundle whose payload is MESSAGE.
picod3tn_received() {
    local node=$1 log=$2 message=$3 expected byte
    expected="payload:["
    for byte in $(printf '%s' "$message" | od -An -tu1); do
        expected+="${byte},"
    done
    expected+="]"
    picod3tn_exec "$node" cat "$log" 2>/dev/null | tr -d ' \n' | grep -qF "$expected"
}

# picod3tn_wait_received NODE LOG MESSAGE TIMEOUT
picod3tn_wait_received() {
    local node=$1 log=$2 message=$3 timeout=$4 i
    for ((i=1; i<=timeout; i++)); do
        if picod3tn_received "$node" "$log" "$message"; then
            return 0
        fi
        sleep 1
    done
    return 1
}
