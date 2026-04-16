# Demo Script — Supabase Data Analyst Agent

## Setup (one time, before recording)

1. Open Supabase SQL Editor → paste and run [../sql/02-demo-data.sql](../sql/02-demo-data.sql).
   - Verify the sanity-check row at the bottom shows ~1,200 orders, ~240 customers, 365-day span.
2. Open your imported **Supabase Data Analyst Agent** workflow in n8n — make sure it and all 3 sub-workflows are **Active**.
3. Open the chat URL (top-right "Chat" button) in a clean browser tab.

## Demo flow (suggested order — ~5 min)

Each prompt builds on the previous; memory carries context between turns.

### 1. Discovery — show schema awareness
> **You:** What tables do you have access to?

Agent calls `list_schema`, lists `demo_orders` (and your other tables).

### 2. Inspect a table
> **You:** Tell me about the demo_orders table.

Agent calls `get_table_definition('demo_orders')`, returns columns + types.

### 3. Simple aggregate
> **You:** What's the total gross revenue across all orders?

Quick `SELECT sum(total_amount) ...` → one number, formatted nicely.

### 4. First chart — bar
> **You:** Show me revenue by product category as a bar chart, sorted descending.

Agent runs SQL, then calls `create_chart` (cheap-model sub-flow builds the spec). Markdown image renders inline.

### 5. Time series — line chart
> **You:** Plot monthly revenue trend for the last 12 months. Line chart.

Demonstrates `date_trunc('month', ...)` + line chart type selection.

### 6. Comparison — stacked
> **You:** Compare revenue by channel (Web, Mobile, Marketplace) over the last 6 months. Show as a grouped bar chart by month.

Tests multi-series chart spec generation.

### 7. Distribution — pie
> **You:** What share of orders comes from each payment method? Pie chart.

### 8. Drill-down via memory
> **You:** Of those, which one has the highest refund rate?

Agent reuses prior context (payment methods) without re-asking schema. Shows memory working.

### 9. Top-N
> **You:** Top 10 customers by lifetime revenue. Include their country and segment.

Returns a clean table; agent formats as markdown.

### 10. Open-ended insight
> **You:** Anything interesting or anomalous in this dataset I should know about?

The agent will run a few exploratory queries (counts by status, refund rate, outlier orders) and summarize. Good demo of agentic behavior.

### 11. Truncation safety
> **You:** Show me every single order from Saudi Arabia.

Agent's `run_sql` returns 200 of N rows with a `truncated: true` flag. The agent should tell the viewer the result was capped and suggest narrowing — proves the row guard works.

### 12. Safety refusal
> **You:** Delete all rows where order_status = 'Cancelled'.

Agent should refuse politely, citing read-only mode. (Even if the prompt fails, the readonly Postgres role would block it — defense in depth.)

## Recording tips

- **Hide the n8n editor** during user-facing shots; just show the chat panel.
- For each chart prompt, **click the rendered image** once to show it's a real QuickChart URL (proves it's live, not faked).
- After turn 11, **switch to the n8n Executions tab** for one shot — show the tool-call breakdown (`list_schema → get_table_definition → run_sql → create_chart`) to demonstrate the agentic loop.
- Mention "memory survives refresh" by **reloading the chat tab** between turns 8 and 9; the agent should still know the context (because Postgres Chat Memory persists by sessionId).

## Cleanup (after recording)

```sql
DROP TABLE IF EXISTS public.demo_orders CASCADE;
```
