# Essential Agentic Automations — Claude Code Plugin Marketplace

## Install

```bash
# Add the marketplace (local path, or a git URL once pushed)
/plugin marketplace add /media/daghan/DATA/Daghan/git/Essential-Agentic-Automations-EA2/plugin-marketplace

# Install a plugin
/plugin install higgsfield-training-video@essential-agentic-automations
```

### Codex / ChatGPT

The Codex marketplace catalog is `.agents/plugins/marketplace.json`; each plugin's Codex manifest is `plugins/<plugin>/.codex-plugin/plugin.json`.

```bash
codex plugin marketplace add /media/daghan/DATA/Daghan/git/Essential-Agentic-Automations-EA2/plugin-marketplace
```

Then open `/plugins` in Codex and install `higgsfield-training-video`.

## Plugins

| Plugin | Description |
|---|---|
| `higgsfield-training-video` | Plan and generate step-by-step training videos with Higgsfield using the bundled Cuboe avatar, with live model cost comparisons in AUD. Bundles the Higgsfield MCP server (`https://mcp.higgsfield.ai/mcp`). |

## Layout

```
.claude-plugin/marketplace.json        # marketplace catalog
plugins/<plugin>/.claude-plugin/plugin.json
plugins/<plugin>/skills/<skill>/SKILL.md
```

The `higgsfield-training-video` folder also keeps its original Codex manifest (`.codex-plugin/`) and agent-plugins files (`plugin.json`, `mcp.json`), so the same folder works in both ecosystems.

## Validate

```bash
claude plugin validate .
claude plugin validate plugins/higgsfield-training-video
```
