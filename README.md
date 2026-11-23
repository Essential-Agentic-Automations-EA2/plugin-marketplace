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

## Testing

`tests/run-tests.sh` tests every plugin against the engines inside both desktop apps: the Claude Code build bundled in **Claude Desktop** and the Codex build bundled in the **ChatGPT desktop app**. In CI, where the desktop apps aren't installed, it uses the `claude` and `codex` CLIs. Each stage starts from a throwaway config, like a first launch, so your real `~/.claude` and `~/.codex` are never touched.

| Stage | What it checks | Cost |
|---|---|---|
| `static` | Claude and Codex catalogs and manifests agree; referenced files exist; skills are well-formed; `claude plugin validate`; a changed plugin had its version bumped | free |
| `mcp-endpoint` | Each plugin's remote MCP server is up and advertises OAuth login | free |
| `install-claude` | Fresh install in the Claude Desktop engine; plugin enabled; MCP server registered on first load | free |
| `install-codex` | Same in the ChatGPT desktop engine | free |
| `eval-claude` | `claude plugin eval` on `plugins/*/evals/`: skill fires, timed Cuboe script with per-line timed narration, live model lookup + credit quote via mocked Higgsfield tools, Wan 3.0 quoted at 480p, credits kept separate from AUD, **never calls `generate_video`** | ~$0.30 |
| `eval-codex` | The `codex`-tagged eval prompts run through `codex exec`; same script, timed-audio, Cuboe-avatar and no-generation checks | ChatGPT plan usage |

Models under test: **Claude Haiku** (`EVAL_MODEL`, default `haiku`) and **GPT-6-Luna** (`CODEX_MODEL`, default `gpt-6-luna`). LLM graders are judged by Sonnet (`JUDGE_MODEL`).

```bash
tests/run-tests.sh --fast          # free stages (~10 s)
tests/run-tests.sh                 # everything
tests/run-tests.sh --only eval-claude
```

No test can spend Higgsfield credits: the agent under test has no Higgsfield login, and on the Claude side the Higgsfield tools are replaced by mocks.

**When tests run**
- **Every push:** a pre-push hook in `.githooks/pre-push` runs the free tier. Enable it once per clone with `git config core.hooksPath .githooks`, and set `PLUGIN_TESTS_FULL=1` to also run the workflow evals.
- **CI:** `.github/workflows/plugin-tests.yml` runs on pushes to `main` and on pull requests that touch plugins, catalogs or tests, plus once a week. The workflow evals need the repo secrets `ANTHROPIC_API_KEY` and `OPENAI_API_KEY`; without them those stages are skipped.

**Adding tests:** add a case folder under `plugins/<plugin>/evals/`. See the [Claude Code plugin eval docs](https://code.claude.com/docs/en/plugin-evals). Tag a case with `codex` to also run it in the ChatGPT engine.

## Validate

```bash
claude plugin validate .
claude plugin validate plugins/higgsfield-training-video
```
