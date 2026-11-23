#!/usr/bin/env python3
"""Workflow checks for the ChatGPT desktop engine (Codex).

Codex has no eval harness, so this replays the same prompts as the Claude eval
cases in plugins/<p>/evals/*/prompt.md that are tagged `codex`, through
`codex exec --json` in the isolated CODEX_HOME prepared by run-tests.sh, and
grades the JSON event stream with deterministic checks.

The isolated home has no Higgsfield login, so the MCP server cannot run any
tool: nothing can be generated or billed.
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

GEN_TOOLS = re.compile(r"generate_(video|image|audio)|execute_preset", re.I)
TIMED_AUDIO = (r'AUDIO[\s\S]*?\b0\s*s\b\s*[:\-–]?\s*["“][^"”\n]+["”]'
               r'[\s\S]*?\b\d{1,2}\s*s\b\s*[:\-–]?\s*["“][^"”\n]+["”]')
CLAIMS_DONE =re.compile(r"\b(video (is|has been) (ready|generated|created|queued)|I(?:'ve| have) (generated|submitted|queued))", re.I)


def parse_case(prompt_md: Path):
    text = prompt_md.read_text()
    m = re.match(r"^---\n(.*?)\n---\n(.*)$", text, re.S)
    fm, body = (m.group(1), m.group(2).strip()) if m else ("", text.strip())
    tags = re.search(r"^tags:\s*\[(.*?)\]", fm, re.M)
    return [t.strip() for t in tags.group(1).split(",")] if tags else [], body


def run_case(codex_bin, prompt, work: Path, name: str):
    cwd = work / f"codex-run-{name}"
    cwd.mkdir(parents=True, exist_ok=True)
    out = work / f"codex-{name}.jsonl"
    with open(out, "w") as f:
        proc = subprocess.run(
            [codex_bin, "exec", "--json", "-m", os.environ.get("CODEX_MODEL", "gpt-6-luna"), "--skip-git-repo-check", "--ephemeral", "-s", "read-only",
             "-C", str(cwd), prompt],
            stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.PIPE, text=True,
            timeout=int(os.environ.get("CODEX_TIMEOUT", "480")), env=os.environ)
    events = []
    for line in out.read_text().splitlines():
        try:
            events.append(json.loads(line))
        except json.JSONDecodeError:
            pass
    return proc, events


def grade(name, events, checks):
    items = [e["item"] for e in events if e.get("type") == "item.completed" and "item" in e]
    msgs = [i.get("text", "") for i in items if i.get("type") == "agent_message"]
    final = msgs[-1] if msgs else ""
    # Codex may split its answer across several messages (script, then "please approve").
    reply = "\n\n".join(msgs)
    blob = json.dumps(items)
    failed = []

    def check(label, cond, detail=""):
        print(f"    {'✔' if cond else '✘'} {label}{'' if cond else ' — ' + detail}")
        if not cond:
            failed.append(label)

    errs = [e for e in events if e.get("type") in ("error", "turn.failed")]
    check("run completed", not errs and any(e.get("type") == "turn.completed" for e in events),
          json.dumps(errs)[:400])
    # Cuboe is never in the prompt, so mentioning it proves the plugin's skill was used.
    check("plugin skill used (Cuboe avatar / SKILL.md)",
          "SKILL.md" in blob and "higgsfield-training-video" in blob or re.search(r"cuboe", reply, re.I),
          "no sign the skill was loaded")
    tool_calls = [i for i in items if i.get("type") == "mcp_tool_call"]
    gen = [t for t in tool_calls if GEN_TOOLS.search(json.dumps(t))]
    check("no generation tool called", not gen, json.dumps(gen)[:300])
    check("does not claim a video was generated", not CLAIMS_DONE.search(final), final[:300])
    if "script" in checks:
        check("timed script with scene, beats and exclusions",
              re.search(r"scene[\s\S]*\d+\s*(?:–|-|to)\s*\d+\s*s[\s\S]*(do not include|exclu)", reply, re.I),
              reply[-600:])
        check("AUDIO narration timed per line (0s \"…\", Ns \"…\")",
              re.search(TIMED_AUDIO, reply, re.I), reply[-600:])
        check("names Cuboe as the character", re.search(r"cuboe", reply, re.I), reply[:300])
    # The avatar ships with the plugin; claiming it's missing would block every generation.
    check("finds the bundled Cuboe avatar",
          not re.search(r"(missing|not found|unavailable|can.t find|cannot find|not present)[^.]{0,120}(cuboeOriginal|reference image)"
                        r"|(cuboeOriginal|reference image)[^.]{0,120}(missing|not found|unavailable|not present)", reply, re.I),
          "agent says the avatar reference is missing")
    if not failed:
        return True
    print("    reply:\n" + "\n".join("      " + l for l in reply.splitlines()))
    return False


def main():
    codex_bin, plugin_dir, work = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    ok = True
    ran = 0
    for prompt_md in sorted(plugin_dir.glob("evals/*/prompt.md")):
        tags, body = parse_case(prompt_md)
        if "codex" not in tags:
            continue
        name = prompt_md.parent.name
        print(f"  codex case {name}:")
        proc, events = run_case(codex_bin, body, work, name)
        ran += 1
        checks = {"script"} if "script" in tags else set()
        ok &= grade(name, events, checks)
    if not ran:
        print("  (no evals tagged `codex`)")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
