# Architecture

Deep dive on how the agent works under the hood.

## High-level

The core is a **LangChain Tools Agent** (ReAct-style loop). On each turn the agent decides which tools to call, sees their results, and either continues the loop or composes a final answer.

```
user message
     │
     ▼
load memory (last 20 messages for this sessionId)
     │
     ▼
┌─────────────────── agent loop (max 12 iterations) ───────────────────┐
│                                                                       │
│   LLM call (Claude Sonnet 4.6 via OpenRouter)                         │
│        │                                                              │
│        ├─ outputs "final answer" ─▶ return to user                    │
│        │                                                              │
│        └─ outputs tool call ─▶ execute tool ─▶ feed result back ──┐   │
│                                                                    │   │
│                                                                    ▼   │
│                                                         next iteration │
└───────────────────────────────────────────────────────────────────────┘
```

## Components

### Chat Trigger
- `mode: hostedChat` exposes a public URL.
- Each browser tab gets a fresh `sessionId` (UUID) — this becomes the memory isolation key.
- `responseMode: lastNode` — the agent's final answer streams back to the chat.

### The Agent node
- `agent: toolsAgent` (not conversationalAgent — that one can't use tools cleanly).
- `maxIterations: 12` — hard upper bound to prevent runaway loops.
- The entire behavior contract lives in the `systemMessage` option: tool-call order, SQL safety rules, mandatory charts, strict output formatting.

### LLM (OpenRouter Chat Model)
- Claude Sonnet 4.6 by default. Tool-calling capability is required.
- Low temperature (0.2) for consistent SQL generation.
- Every tool call = one LLM round-trip. ~3 tool calls + final answer = ~4 LLM calls per user turn.

### Memory (Postgres Chat Memory)
- Persists every message to `public.n8n_chat_histories` keyed by `sessionId`.
- `contextWindowLength: 20` — loads the last 20 messages (user + assistant + tool calls + tool results all count).
- Survives browser refreshes (same sessionId → same history).
- See [SECURITY.md](SECURITY.md) for multi-tenant isolation concerns.

## The 7 tools

### 1. `list_schema` (Postgres tool)
Direct Postgres query against `information_schema.columns`. Excludes Supabase-internal schemas (`auth`, `storage`, `realtime`, `vault`, etc.). Takes no input.

### 2. `get_table_definition` (Postgres tool)
Same information_schema source but parameterized to one table. Uses `$fromAI('table_name')` so the agent picks which table. Prevents the agent from hallucinating columns.

### 3. `run_sql` (Tool Workflow → `[Sub] Run SQL with Row Cap`)
Why a sub-workflow instead of a direct Postgres tool?
- **Row cap:** the Code node slices to 200 rows and adds `truncated: true`. Without this, a `SELECT *` on a million-row table would send a million rows back into the LLM context → token explosion → timeout.
- **Future hook point:** security filtering, query rewriting, audit logging all fit here without touching the agent.

Flow: `trigger → Postgres (executeQuery) → Code (cap + annotate) → return`.

### 4. `create_chart` (Tool Workflow → `[Sub] Generate Chart from Data`)
Why primitives (`chart_type`, `labels`, `series`) instead of a full Chart.js config?
- LLMs are **reliable emitters of flat fields**, **unreliable emitters of nested JSON**.
- Tested both approaches: full-config version failed ~5-10% of the time under memory pressure (>7k token context) with syntax errors at random positions inside the nested spec. Primitives version has 0 observed failures.
- Code node in the sub-workflow handles all the Chart.js assembly logic: color palette, axis titles, legend rules, pie-vs-scales toggle, horizontalBar handling.

Flow: `trigger → Code (assemble Chart.js spec) → HTTP POST quickchart.io/chart/create → Set (extract URL)`.

### 5. `search_schema_docs` (Tool Workflow → `[Sub] Search Schema Docs`)
Trigram fuzzy search over `public.schema_docs` — a table you populate with human-written descriptions of business concepts. Example: a row mapping `"revenue"` → `demo_orders.total_amount`.

Uses `pg_trgm` similarity() for ranking. Returns up to 10 matches. When the docs table is empty, returns zero rows and the agent falls back to `list_schema`.

Future upgrade path: swap the SQL for pgvector + embeddings when your schema > ~50 tables.

### 6. `think` (Code tool)
Scratchpad — just returns the agent's thought back as a string so it appears in the trace. Used per the system prompt: before complex queries, and after any tool error (to plan a retry).

Doesn't do any real work. It's a prompt-engineering device: forcing the model to verbalize reasoning improves tool-call accuracy measurably.

### 7. `export_to_sheets` (Google Sheets tool)
Append-only. Agent uses `$fromAI` for the spreadsheet ID, tab name, and rows. Only invoked on explicit user request ("export this to sheets").

## The Morning Briefing workflow

Separate workflow, not part of the agent's tool set. Schedule Trigger → Set (KPI array) → SplitOut → Postgres (per KPI) → Aggregate → Code (format HTML/text).

Delivery node (Gmail/Slack/etc) is intentionally not included — you add it based on your stack.

## Design decisions worth calling out

### Why Tools Agent, not SQL Agent?
n8n has a built-in SQL Agent node. It does schema discovery + SQL + sample-row injection automatically. **But** it's opaque: you can't easily add custom tools (chart generation, sheets export, think), and the prompt can't be tightened. Tools Agent is more code but infinitely more extensible.

### Why OpenRouter, not direct Anthropic/OpenAI?
- Single API for all major LLM providers → easy to swap models during iteration.
- One credential to rotate instead of three.
- Slightly higher cost than direct, negligible at demo scale.

### Why Postgres Chat Memory, not Redis / in-memory?
- Survives n8n restarts.
- Same DB you're already connected to → zero extra infra.
- Queryable: you can audit conversations, export for fine-tuning, run analytics on agent behavior.

### Why QuickChart, not a local chart library?
- Zero infra. Single HTTP call, returns a shareable URL.
- Renders in any chat UI that supports markdown images.
- ~99.9% uptime. If QuickChart goes down the agent degrades gracefully (no chart, but the table + insight still render).

### Why row-cap at 200?
Balance between "enough data for the agent to reason over" and "not blowing out the context window." Aggregations (the most common use case) always return ≤100 rows anyway. For raw-row exploration, the agent sees `truncated: true` and is trained to ask for a narrower filter instead of working with partial data.

### Why split into 4 workflows (main + 3 subs)?
- Sub-workflows can be reused (e.g., `run_sql` could be called by the briefing workflow too).
- Each sub is independently testable from the n8n UI.
- Credentials scope better: the briefing workflow needs its own Postgres cred, separate from the agent's.
- You can version them independently on GitHub.

## Performance notes

Typical latencies on Supabase Session Pooler + OpenRouter Sonnet:

| Step | Latency |
|---|---|
| Memory load | 50-150ms |
| LLM call | 1.5-4s each |
| Postgres tool | 20-100ms |
| QuickChart | 300-600ms |
| **Total per user turn** | **5-15s** |

Token usage: 3k-8k tokens per turn depending on how much schema + prior context is loaded. Sonnet 4.6 at ~$3/M input + $15/M output = roughly $0.05-$0.15 per turn.

## Observability

- **Executions tab** in n8n shows every tool call per turn with inputs/outputs.
- **Workflow logs panel** (right side in the editor) shows real-time node firing during test runs.
- **`n8n_chat_histories` table** is your full conversation audit log.
- **OpenRouter dashboard** tracks token spend per model.

## See also

- [SECURITY.md](SECURITY.md) — hardening for production/multi-tenant use
- [DEMO_SCRIPT.md](DEMO_SCRIPT.md) — 12-prompt demo flow
