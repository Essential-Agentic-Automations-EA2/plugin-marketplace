# Higgsfield Training Video

Turn a learning topic into a calm, step-by-step training video generated with Higgsfield. Every clip uses the bundled Cuboe avatar (`skills/higgsfield-training-video/assets/cuboeOriginal.jpg`) as the image reference.

## What it does

1. Clarifies the lesson and always asks where it takes place (for example, a classroom, playground, bathroom, or community setting) and how long it should be (default 30 seconds).
2. Writes a timed script (scene, action beats, pace, audio, camera, exclusions) for you to review.
3. Compares live Higgsfield models with API cost estimates in AUD (RBA exchange rate) and in-app credit quotes shown separately.
4. Defaults to Wan 3.0 at 480p, checked against the live Higgsfield model catalog (if 480p is ever dropped, the lowest supported resolution is proposed and clearly flagged).
5. Generates only after you choose a model and approve the spend.

## Setup

The plugin bundles the Higgsfield MCP server (`https://mcp.higgsfield.ai/mcp`). On first use, open the Higgsfield MCP connection flow (in Codex, use `/mcp` if needed), complete Higgsfield sign-in and authorization in the browser it opens, then return to chat. Never share your password in chat.

## Usage

Ask something like: "Make a 30-second training video showing how to wash your hands."
