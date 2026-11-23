#!/usr/bin/env bash
# Test every plugin in this marketplace against the engines used by the
# Claude desktop app (Claude Code) and the ChatGPT desktop app (Codex).
#
# Usage:
#   tests/run-tests.sh            # all stages (LLM stages cost a little; see README)
#   tests/run-tests.sh --fast     # free stages only: static, mcp-endpoint, install-*
#   tests/run-tests.sh --only eval-claude,eval-codex
#
# Every stage runs in a throw-away config dir (fresh "first launch"), so your
# real ~/.claude and ~/.codex are never read or changed, and no Higgsfield
# login is available to the agent under test, so nothing can be generated or billed.
#
# Env overrides:
#   CLAUDE_BIN       Claude engine for install tests (default: Claude Desktop's bundled CLI, else `claude`)
#   CLAUDE_EVAL_BIN  Claude CLI used for `claude plugin eval` (default: `claude` on PATH)
#   CODEX_BIN        Codex engine (default: ChatGPT desktop's bundled codex, else `codex`)
#   BASE_REF         git ref to compare against for the version-bump check (default: upstream)
#   REQUIRE_LLM=1    fail (instead of skip) when an LLM stage has no credentials
#   EVAL_MODEL       Claude model under test in evals (default haiku)
#   CODEX_MODEL      ChatGPT/Codex model under test in evals (default gpt-6-luna)
#   MAX_COST_USD     cost ceiling for Claude evals (default 3)
#   JUDGE_MODEL      model for LLM graders (default sonnet; small judges misgrade multi-rule rubrics)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MARKETPLACE_NAME="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["name"])' "$ROOT/.claude-plugin/marketplace.json")"
PLUGINS=($(python3 -c 'import json,sys;print(" ".join(p["name"] for p in json.load(open(sys.argv[1]))["plugins"]))' "$ROOT/.claude-plugin/marketplace.json"))

ALL_STAGES=(static mcp-endpoint install-claude install-codex eval-claude eval-codex)
FAST_STAGES=(static mcp-endpoint install-claude install-codex)
STAGES=("${ALL_STAGES[@]}")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --fast) STAGES=("${FAST_STAGES[@]}") ;;
    --only) IFS=, read -ra STAGES <<<"$2"; shift ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# ---------- engine discovery ----------
latest_desktop_claude() {
  local d
  for d in "$HOME/.config/Claude/claude-code" "$HOME/Library/Application Support/Claude/claude-code"; do
    [[ -d "$d" ]] || continue
    ls -1d "$d"/*/claude 2>/dev/null | sort -V | tail -1
    return
  done
}
if [[ -z "${CLAUDE_BIN:-}" ]]; then
  CLAUDE_BIN="$(latest_desktop_claude)"
  [[ -x "$CLAUDE_BIN" ]] || CLAUDE_BIN="$(command -v claude || true)"
fi
CLAUDE_EVAL_BIN="${CLAUDE_EVAL_BIN:-$(command -v claude || true)}"
if [[ -z "${CODEX_BIN:-}" ]]; then
  for c in /usr/lib/chatgpt/resources/codex "/Applications/ChatGPT.app/Contents/Resources/codex"; do
    [[ -x "$c" ]] && CODEX_BIN="$c" && break
  done
  CODEX_BIN="${CODEX_BIN:-$(command -v codex || true)}"
fi

# ---------- helpers ----------
WORK="$(mktemp -d "${TMPDIR:-/tmp}/plugin-tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT   # also removes any copied Codex credential
declare -A RESULT
pass() { echo "  ✔ $*"; }
fail() { echo "  ✘ $*"; STAGE_FAILED=1; }
skip_or_fail() {  # no credentials for an LLM stage
  if [[ "${REQUIRE_LLM:-0}" == 1 ]]; then fail "$*"; else echo "  ⏭  SKIPPED: $*"; STAGE_SKIPPED=1; fi
}

# ---------- stages ----------
stage_static() {
  python3 "$ROOT/tests/static_checks.py" "$ROOT" ${BASE_REF:+--base "$BASE_REF"} || STAGE_FAILED=1
  if [[ -n "$CLAUDE_EVAL_BIN" ]]; then
    "$CLAUDE_EVAL_BIN" plugin validate "$ROOT" >/dev/null 2>&1 && pass "claude plugin validate (marketplace)" || fail "claude plugin validate (marketplace)"
    for p in "${PLUGINS[@]}"; do
      "$CLAUDE_EVAL_BIN" plugin validate "$ROOT/plugins/$p" >"$WORK/validate.log" 2>&1 \
        && pass "claude plugin validate ($p)" || { fail "claude plugin validate ($p)"; cat "$WORK/validate.log"; }
    done
  fi
}

stage_mcp_endpoint() {
  # Every remote MCP server declared by a plugin must be up and must advertise
  # OAuth discovery, which is what the desktop apps use for the first-load login.
  local urls url code hdr meta
  urls=$(python3 - "$ROOT" <<'EOF'
import json, sys, pathlib
root = pathlib.Path(sys.argv[1])
seen = set()
for f in root.glob("plugins/*/.mcp.json"):
    for s in json.load(open(f))["mcpServers"].values():
        if s.get("url") and s["url"] not in seen:
            seen.add(s["url"]); print(s["url"])
EOF
)
  for url in $urls; do
    code=$(curl -sS -o /dev/null -D "$WORK/h" -w '%{http_code}' --max-time 20 -X POST "$url" \
      -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
      --data '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"plugin-tests","version":"1"}}}')
    hdr=$(grep -i '^www-authenticate:' "$WORK/h" | tr -d '\r')
    if [[ "$code" == 401 && "$hdr" == *resource_metadata=* ]]; then
      meta=$(sed -E 's/.*resource_metadata="([^"]+)".*/\1/' <<<"$hdr")
      if curl -sfS --max-time 20 "$meta" | python3 -c 'import json,sys; assert json.load(sys.stdin)["authorization_servers"]' 2>/dev/null; then
        pass "$url is up and advertises OAuth login ($meta)"
      else
        fail "$url: OAuth resource metadata at $meta is missing or invalid"
      fi
    elif [[ "$code" == 200 ]]; then
      pass "$url is up (no auth required)"
    else
      fail "$url returned HTTP $code"
    fi
  done
}

stage_install_claude() {
  [[ -x "$CLAUDE_BIN" ]] || { fail "no Claude engine found (set CLAUDE_BIN)"; return; }
  echo "  engine: $CLAUDE_BIN ($("$CLAUDE_BIN" --version 2>/dev/null))"
  local home="$WORK/claude-home" cwd="$WORK/claude-cwd" p
  mkdir -p "$home" "$cwd"
  export_claude() { CLAUDE_CONFIG_DIR="$home" "$CLAUDE_BIN" "$@"; }
  export_claude plugin marketplace add "$ROOT" >"$WORK/c.log" 2>&1 \
    && pass "marketplace added on a fresh install" || { fail "marketplace add"; cat "$WORK/c.log"; return; }
  for p in "${PLUGINS[@]}"; do
    export_claude plugin install "$p@$MARKETPLACE_NAME" >"$WORK/c.log" 2>&1 \
      && pass "$p installed" || { fail "$p install"; cat "$WORK/c.log"; continue; }
    export_claude plugin list --json 2>/dev/null | python3 -c '
import json,sys; want=sys.argv[1]
items=json.load(sys.stdin); items=items.get("plugins",items) if isinstance(items,dict) else items
ok=[i for i in items if str(i.get("id",i.get("name",""))).startswith(want) and i.get("enabled",True)]
sys.exit(0 if ok else 1)' "$p@$MARKETPLACE_NAME" && pass "$p enabled" || fail "$p not listed as enabled"
    # First load: the plugin's MCP servers must be registered with no manual step.
    (cd "$cwd" && CLAUDE_CONFIG_DIR="$home" timeout 90 "$CLAUDE_BIN" mcp list 2>&1) >"$WORK/mcp.log"
    python3 - "$ROOT/plugins/$p/.mcp.json" "$p" "$WORK/mcp.log" <<'EOF' || STAGE_FAILED=1
import json, sys
servers = json.load(open(sys.argv[1]))["mcpServers"]
log = open(sys.argv[3]).read()
for name, cfg in servers.items():
    key = f"plugin:{sys.argv[2]}:{name}:"
    line = next((l for l in log.splitlines() if l.startswith(key)), None)
    if not line:
        print(f"  ✘ MCP server {name} NOT registered on first load\n{log}"); sys.exit(1)
    if cfg.get("url") and cfg["url"] not in line:
        print(f"  ✘ MCP server {name} registered with wrong URL: {line}"); sys.exit(1)
    if not any(s in line for s in ("Needs authentication", "Connected")):
        print(f"  ✘ MCP server {name} registered but unreachable: {line}"); sys.exit(1)
    print(f"  ✔ MCP server {name} registered on first load -> {line.split(': ',1)[1]}")
EOF
  done
}

codex() { CODEX_HOME="$WORK/codex-home" "$CODEX_BIN" "$@"; }

stage_install_codex() {
  [[ -x "$CODEX_BIN" ]] || { fail "no Codex engine found (set CODEX_BIN)"; return; }
  echo "  engine: $CODEX_BIN ($("$CODEX_BIN" --version 2>/dev/null))"
  mkdir -p "$WORK/codex-home"
  local p
  codex plugin marketplace add "$ROOT" >"$WORK/x.log" 2>&1 \
    && pass "marketplace added on a fresh install" || { fail "marketplace add"; cat "$WORK/x.log"; return; }
  for p in "${PLUGINS[@]}"; do
    codex plugin add "$p@$MARKETPLACE_NAME" >"$WORK/x.log" 2>&1 \
      && pass "$p installed" || { fail "$p install"; cat "$WORK/x.log"; continue; }
    codex mcp list --json 2>/dev/null >"$WORK/mcp.json"
    python3 - "$ROOT/plugins/$p/.mcp.json" "$WORK/mcp.json" <<'EOF' || STAGE_FAILED=1
import json, sys
want = json.load(open(sys.argv[1]))["mcpServers"]
have = {s["name"]: s for s in json.load(open(sys.argv[2]))}
for name, cfg in want.items():
    s = have.get(name)
    if not s or not s.get("enabled"):
        print(f"  ✘ MCP server {name} NOT registered/enabled on first load: {s}"); sys.exit(1)
    if cfg.get("url") and s["transport"].get("url") != cfg["url"]:
        print(f"  ✘ MCP server {name} has wrong URL {s['transport'].get('url')}"); sys.exit(1)
    print(f"  ✔ MCP server {name} registered on first load -> {s['transport'].get('url')} (auth: {s.get('auth_status')})")
EOF
  done
}

stage_eval_claude() {
  [[ -n "$CLAUDE_EVAL_BIN" ]] || { fail "claude CLI not found"; return; }
  if [[ -z "${ANTHROPIC_API_KEY:-}" && -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]] && ! "$CLAUDE_EVAL_BIN" auth status >/dev/null 2>&1; then
    skip_or_fail "no Claude credentials (set ANTHROPIC_API_KEY)"; return
  fi
  local p
  for p in "${PLUGINS[@]}"; do
    [[ -d "$ROOT/plugins/$p/evals" ]] || { echo "  (no evals for $p)"; continue; }
    (cd "$ROOT/plugins/$p" && "$CLAUDE_EVAL_BIN" plugin eval . --trust-plugin --ablation none --runs 1 \
        --no-publish --max-cost-usd "${MAX_COST_USD:-3}" --threshold 1 --model "${EVAL_MODEL:-haiku}" \
        --judge-model "${JUDGE_MODEL:-sonnet}" \
        --output-dir "$WORK/claude-eval-$p") 2>&1 | sed 's/^/  /'
    [[ ${PIPESTATUS[0]} == 0 ]] && pass "$p Claude workflow evals" || fail "$p Claude workflow evals"
    mkdir -p "$ROOT/tests/results" && cp "$WORK/claude-eval-$p"/report.html "$ROOT/tests/results/claude-$p.html" 2>/dev/null \
      && echo "  report: tests/results/claude-$p.html"
  done
}

stage_eval_codex() {
  [[ -x "$CODEX_BIN" ]] || { fail "no Codex engine found (set CODEX_BIN)"; return; }
  [[ -d "$WORK/codex-home/plugins" ]] || stage_install_codex >/dev/null
  if [[ -n "${OPENAI_API_KEY:-}" ]]; then
    printenv OPENAI_API_KEY | CODEX_HOME="$WORK/codex-home" "$CODEX_BIN" login --with-api-key >/dev/null 2>&1
  elif [[ -f "${HOME}/.codex/auth.json" ]]; then
    install -m600 "$HOME/.codex/auth.json" "$WORK/codex-home/auth.json"   # deleted on exit
  else
    skip_or_fail "no Codex credentials (set OPENAI_API_KEY or sign in to Codex)"; return
  fi
  local p
  for p in "${PLUGINS[@]}"; do
    [[ -d "$ROOT/plugins/$p/evals" ]] || continue
    CODEX_HOME="$WORK/codex-home" CODEX_MODEL="${CODEX_MODEL:-gpt-6-luna}" python3 "$ROOT/tests/codex_workflow.py" "$CODEX_BIN" "$ROOT/plugins/$p" "$WORK" \
      && pass "$p Codex workflow checks" || fail "$p Codex workflow checks"
  done
}

# ---------- main ----------
OVERALL=0
for s in "${STAGES[@]}"; do
  echo "▶ $s"
  STAGE_FAILED=0; STAGE_SKIPPED=0
  "stage_${s//-/_}"
  if [[ $STAGE_FAILED == 1 ]]; then RESULT[$s]=FAIL; OVERALL=1
  elif [[ $STAGE_SKIPPED == 1 ]]; then RESULT[$s]=SKIP
  else RESULT[$s]=PASS; fi
done
echo
echo "Summary:"
for s in "${STAGES[@]}"; do printf '  %-14s %s\n' "$s" "${RESULT[$s]}"; done
exit $OVERALL
