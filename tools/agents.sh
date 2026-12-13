#!/bin/bash
# Extras for the Claude Code and Codex CLIs. Each command acts on whichever CLI is installed.
#   agents.sh plugins          Ponytail and Terse (run by setup-common.sh, one line per CLI)
#   agents.sh mcp [server...]  MCP servers, interactive: notion atlassian ucsf-confluence (default: all)
# Model, approval and runtime settings stay user-managed.
set -euo pipefail
export PATH="$HOME/.local/bin:$HOME/.asdf/shims:$PATH"

have() { command -v "$1" >/dev/null 2>&1; }

. "$(dirname "${BASH_SOURCE[0]}")/step.sh"

# A plugin that is already listed is left alone; updates go through each CLI.
claude_plugins() {
  local listed rc=0
  listed=$(claude plugin list 2>/dev/null) || true
  grep -q ' ponytail@' <<<"$listed" \
    || claude plugin install ponytail --marketplace DietrichGebert/ponytail || rc=1
  grep -q ' terse@' <<<"$listed" \
    || claude plugin install terse --marketplace lowenbjer/claude-terse || rc=1
  return "$rc"
}

codex_plugins() {
  local listed rc=0
  listed=$(codex plugin marketplace list 2>/dev/null) || true
  grep -q '^ponytail ' <<<"$listed" \
    || { codex plugin marketplace add DietrichGebert/ponytail && codex plugin add ponytail@ponytail; } || rc=1
  grep -q '^terse ' <<<"$listed" \
    || { codex plugin marketplace add lowenbjer/claude-terse && codex plugin add terse@terse; } || rc=1
  return "$rc"
}

plugins() {
  if have claude; then
    step "Claude plugins (ponytail, terse)" claude_plugins || true
  else
    echo "Claude plugins (ponytail, terse): skipped, claude is not installed" >&2
  fi
  if have codex; then
    step "Codex plugins (ponytail, terse)" codex_plugins || true
    have node || echo "Codex plugin hooks stay inactive: no node on PATH" >&2
  else
    echo "Codex plugins (ponytail, terse): skipped, codex is not installed" >&2
  fi
}

mcp_notion() {
  case "$1" in
    claude) claude mcp add notion -t http -s user https://mcp.notion.com/mcp ;;
    codex) codex mcp add notion --url https://mcp.notion.com/mcp && codex mcp login notion ;;
  esac
}

mcp_atlassian() {
  case "$1" in
    claude)
      # mcp-remote holds the OAuth tokens, so sign in through it once before registering it.
      npx -y mcp-remote https://mcp.atlassian.com/v1/sse &
      local remote_pid=$!
      read -r -p "Sign in to Atlassian in the browser, then press Enter here..."
      kill "$remote_pid" 2>/dev/null || wait "$remote_pid" 2>/dev/null || true
      claude mcp add atlassian -s user "npx -y mcp-remote https://mcp.atlassian.com/v1/sse"
      ;;
    codex) codex mcp add atlassian --url https://mcp.atlassian.com/v2/mcp && codex mcp login atlassian ;;
  esac
}

# Self-hosted Data Center: the URL has no /wiki suffix and the PAT is a Bearer token
# (CONFLUENCE_PERSONAL_TOKEN). CONFLUENCE_API_TOKEN is Cloud basic auth and gets a 401 here.
# Needs uv and network reachability to wiki.library.ucsf.edu (campus VPN).
mcp_ucsf_confluence() {
  if [ -z "${UCSF_CONFLUENCE_PAT:-}" ]; then
    read -r -s -p "UCSF Confluence Personal Access Token: " UCSF_CONFLUENCE_PAT
    echo ""
  fi
  if [ -z "$UCSF_CONFLUENCE_PAT" ]; then
    echo "No PAT provided; skipping ucsf-confluence." >&2
    return 1
  fi
  case "$1" in
    claude)
      claude mcp add ucsf-confluence -s user \
        -e CONFLUENCE_URL=https://wiki.library.ucsf.edu \
        -e CONFLUENCE_PERSONAL_TOKEN="$UCSF_CONFLUENCE_PAT" \
        -- uvx mcp-atlassian
      ;;
    codex)
      codex mcp add ucsf-confluence \
        --env CONFLUENCE_URL=https://wiki.library.ucsf.edu \
        --env "CONFLUENCE_PERSONAL_TOKEN=$UCSF_CONFLUENCE_PAT" \
        -- uvx mcp-atlassian
      ;;
  esac
}

mcp() {
  local servers=("$@") server cli add
  [ "${#servers[@]}" -gt 0 ] || servers=(notion atlassian ucsf-confluence)
  for server in "${servers[@]}"; do
    add="mcp_${server//-/_}"
    declare -F "$add" >/dev/null || { echo "Unknown MCP server: $server" >&2; exit 1; }
    for cli in claude codex; do
      have "$cli" || { echo "$cli: not installed, $server skipped" >&2; continue; }
      if "$cli" mcp get "$server" >/dev/null 2>&1; then
        echo "$cli: keeping existing $server; remove it first to replace it."
      elif "$add" "$cli"; then
        echo "$cli: added $server"
      else
        echo "$cli: $server not added" >&2
      fi
    done
  done
}

case "${1:-}" in
  plugins | mcp) "$@" ;;
  *)
    sed -n '2,4s/^# //p' "$0" >&2
    exit 1
    ;;
esac
