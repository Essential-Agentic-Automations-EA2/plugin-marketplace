#!/usr/bin/env python3
"""Free, offline consistency checks for the marketplace and every plugin in it.

Checks that the Claude and Codex catalogs list the same plugins, that the two
manifests of each plugin agree, that every referenced file exists, that skills
are well-formed, and (with --base) that a changed plugin had its version bumped
so desktop apps actually pick up the update.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

errors: list[str] = []


def ok(msg):
    print(f"  ✔ {msg}")


def err(msg):
    errors.append(msg)
    print(f"  ✘ {msg}")


def load(path: Path):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        err(f"missing {path}")
    except json.JSONDecodeError as e:
        err(f"invalid JSON in {path}: {e}")
    return None


def frontmatter(text: str) -> dict:
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    if not m:
        return {}
    out = {}
    for line in m.group(1).splitlines():
        if ":" in line and not line.startswith(" "):
            k, v = line.split(":", 1)
            out[k.strip()] = v.strip()
    return out


def check_plugin(root: Path, name: str, claude_entry: dict, codex_entry: dict):
    pdir = root / "plugins" / name
    cm = load(pdir / ".claude-plugin" / "plugin.json")
    xm = load(pdir / ".codex-plugin" / "plugin.json")
    if not cm or not xm:
        return
    before = len(errors)
    for field in ("name", "version", "description"):
        if cm.get(field) != xm.get(field):
            err(f"{name}: {field} differs between Claude ({cm.get(field)!r}) and Codex ({xm.get(field)!r}) manifests")
    if cm.get("name") != name:
        err(f"{name}: manifest name is {cm.get('name')!r}")
    if claude_entry.get("version") and claude_entry["version"] != cm.get("version"):
        err(f"{name}: marketplace.json version {claude_entry['version']} != plugin.json version {cm.get('version')}")
    if len(errors) == before:
        ok(f"{name}: Claude and Codex manifests agree (v{cm.get('version')})")

    # Referenced paths
    refs = {
        "claude mcpServers": cm.get("mcpServers") if isinstance(cm.get("mcpServers"), str) else None,
        "claude icon": cm.get("icon"),
        "codex skills": xm.get("skills"),
        "codex mcpServers": xm.get("mcpServers") if isinstance(xm.get("mcpServers"), str) else None,
        "codex logo": xm.get("interface", {}).get("logo"),
        "codex composerIcon": xm.get("interface", {}).get("composerIcon"),
    }
    for label, rel in refs.items():
        if rel and not (pdir / rel).exists():
            err(f"{name}: {label} points to missing {rel}")
    if cm.get("mcpServers") != xm.get("mcpServers"):
        err(f"{name}: Claude and Codex manifests point at different MCP configs")

    # MCP config
    mcp_path = pdir / (xm.get("mcpServers") or ".mcp.json")
    mcp = load(mcp_path) if mcp_path.exists() else None
    urls = {}
    if mcp:
        before = len(errors)
        for sname, s in mcp.get("mcpServers", {}).items():
            if "url" in s:
                if s.get("type") != "http":
                    err(f"{name}: MCP server {sname} must use type 'http' (works in both Claude and Codex), got {s.get('type')!r}")
                if not s["url"].startswith("https://"):
                    err(f"{name}: MCP server {sname} URL is not https")
                urls[sname] = s["url"]
            elif "command" not in s:
                err(f"{name}: MCP server {sname} has neither url nor command")
        if len(errors) == before:
          ok(f"{name}: MCP config ok ({', '.join(f'{k}={v}' for k, v in urls.items()) or 'stdio'})")

    # Skills
    skills_dir = pdir / "skills"
    skill_dirs = [d for d in skills_dir.iterdir() if d.is_dir()] if skills_dir.is_dir() else []
    if not skill_dirs:
        err(f"{name}: no skills found")
    for sd in skill_dirs:
        md = sd / "SKILL.md"
        if not md.exists():
            err(f"{name}: {sd.name} has no SKILL.md")
            continue
        text = md.read_text()
        fm = frontmatter(text)
        if fm.get("name") != sd.name:
            err(f"{name}: SKILL.md name {fm.get('name')!r} != directory {sd.name!r}")
        if len(fm.get("description", "")) < 20:
            err(f"{name}: {sd.name} needs a real description (used to trigger the skill)")
        # Every bundled asset the skill mentions must exist
        for rel in sorted(set(re.findall(r"`((?:assets|scripts|references)/[^`\s]+)`", text))):
            if not (sd / rel).exists() and not (pdir / rel).exists():
                err(f"{name}: {sd.name}/SKILL.md references missing file {rel}")
        # Codex agents metadata must point at the same MCP URL
        oy = sd / "agents" / "openai.yaml"
        if oy.exists():
            for u in re.findall(r'url:\s*"?([^"\s]+)', oy.read_text()):
                if u not in urls.values():
                    err(f"{name}: {oy.relative_to(root)} uses {u}, not in .mcp.json {list(urls.values())}")
        if not any(sd.name in e for e in errors):
            ok(f"{name}: skill {sd.name} well-formed")


def check_version_bump(root: Path, base: str, names):
    try:
        subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "-q", base + "^{commit}"],
                       check=True, capture_output=True)
    except subprocess.CalledProcessError:
        print(f"  (version-bump check skipped: base {base!r} not found)")
        return
    for name in names:
        changed = subprocess.run(
            ["git", "-C", str(root), "diff", "--name-only", f"{base}...HEAD", "--", f"plugins/{name}"],
            capture_output=True, text=True).stdout.split()
        # Docs and tests don't need a new version; anything users load does.
        shipped = [f for f in changed if "/evals/" not in f and not f.endswith("README.md")]
        if not shipped:
            continue
        old = subprocess.run(["git", "-C", str(root), "show", f"{base}:plugins/{name}/.claude-plugin/plugin.json"],
                             capture_output=True, text=True)
        if old.returncode != 0:
            ok(f"{name}: new plugin")
            continue
        old_v = json.loads(old.stdout).get("version")
        new_v = json.loads((root / "plugins" / name / ".claude-plugin" / "plugin.json").read_text()).get("version")
        if old_v == new_v:
            err(f"{name}: plugin files changed since {base} but version is still {new_v}. "
                f"Bump it in both manifests and .claude-plugin/marketplace.json, or installed desktop apps keep the cached old version.")
        else:
            ok(f"{name}: version bumped {old_v} -> {new_v}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("--base", help="git ref to compare against for the version-bump check")
    a = ap.parse_args()
    root = Path(a.root).resolve()

    claude_mp = load(root / ".claude-plugin" / "marketplace.json")
    codex_mp = load(root / ".agents" / "plugins" / "marketplace.json")
    if not claude_mp or not codex_mp:
        sys.exit(1)
    if claude_mp.get("name") != codex_mp.get("name"):
        err(f"marketplace names differ: Claude {claude_mp.get('name')!r} vs Codex {codex_mp.get('name')!r}")
    c_entries = {p["name"]: p for p in claude_mp["plugins"]}
    x_entries = {p["name"]: p for p in codex_mp["plugins"]}
    if set(c_entries) != set(x_entries):
        err(f"plugin lists differ: only in Claude {sorted(set(c_entries) - set(x_entries))}, "
            f"only in Codex {sorted(set(x_entries) - set(c_entries))}")
    else:
        ok(f"both catalogs list the same {len(c_entries)} plugin(s)")
    for name in sorted(set(c_entries) & set(x_entries)):
        c_src = (root / c_entries[name]["source"]).resolve()
        x_src = (root / x_entries[name]["source"]["path"]).resolve()
        if c_src != x_src or c_src != (root / "plugins" / name).resolve():
            err(f"{name}: catalog sources disagree ({c_src} vs {x_src})")
        check_plugin(root, name, c_entries[name], x_entries[name])

    if a.base:
        check_version_bump(root, a.base, sorted(c_entries))

    if errors:
        print(f"\n{len(errors)} static check(s) failed")
        sys.exit(1)


if __name__ == "__main__":
    main()
