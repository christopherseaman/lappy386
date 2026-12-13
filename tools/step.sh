# Sourced by the setup scripts.
# step "label" command...: runs the command with its output captured, draws a spinner on a
# terminal, then prints one result line. The captured output is shown only on failure.
step() {
  local label=$1 log spin='' rc=0
  shift
  log=$(mktemp)
  if [ -t 1 ]; then
    # kill -0 $$: Ctrl-C ends the script before the kill below, and the loop must end with it.
    (
      frames='|/-\' i=0
      while kill -0 $$ 2>/dev/null; do
        printf '\r%s %s' "${frames:i++%4:1}" "$label"
        sleep 0.1
      done
    ) &
    spin=$!
  fi
  "$@" >"$log" 2>&1 || rc=$?
  if [ -n "$spin" ]; then
    kill "$spin" 2>/dev/null
    wait "$spin" 2>/dev/null || true
    printf '\r\033[K'
  fi
  if [ "$rc" = 0 ]; then
    echo "$label: ok"
  else
    cat "$log" >&2
    echo "$label: failed" >&2
  fi
  rm -f "$log"
  return "$rc"
}
