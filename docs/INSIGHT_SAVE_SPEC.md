---
id: insight-save
type: module-design
status: active
title: Save insight cards to vault, InfraNodus, git, and beyond
parent: search-companion
---

## Responsibility

One **Save** action on an insight card fans out to every configured destination, each keyed by
the same stable identity (`{nanoid}`) so a re-save updates instead of duplicating. Saving is how
an insight leaves Entailment and enters the user's knowledge systems: the Obsidian vault (read by
~40 Bases dashboards), InfraNodus (the concept network), and git (durability and history).

Prototype: PR #3 (branch `cursor/insight-vault-save-a20c`, off `origin/main`) implements the vault
+ InfraNodus pair. This spec supersedes its front matter and extends it to the full destination
set and the ShurIQ contract.

## Save paths

Destinations are a registry: each is a small class under `app/models/insight/` with a uniform
`save`/`write` returning a `Result` (`status`, `message`, plus destination-specific locators).
All configured destinations fire by default; the UI offers per-save toggles and the rake task
takes `--only=` / `--skip=` flags.

### 1. Vault markdown note (the durable write / publish path)

Writes `{JARGON_VAULT_PATH}/{JARGON_VAULT_INSIGHTS_FOLDER}/{slug}.md`
(`JARGON_VAULT_INSIGHTS_FOLDER` default `Insights`). When the vault folder is under Obsidian
Sync, iCloud, or any other sync/durable-write mechanism, the file write **is** the publish — no
separate publishing step exists in this spec. Path-escape guard from PR #3 is kept: the resolved
path must stay inside `JARGON_VAULT_PATH`.

Body: the insight text (HTML stripped, `<strong>` → `**`), then an `## Evidence` section when a
source snippet exists.

### 2. InfraNodus

Create-or-update a statement on graph `INFRANODUS_GRAPH_NAME` (default `entailment-insights`),
carrying the identity token `entailment:{nanoid}` in both the statement text and its category, so
a second save updates in place. Reuses `InfranodusClient` (`lib/infranodus_client.rb`), extended
in place with `statements_for`, `update_statements`, `Error`, and `graph_name` — no second
client. When `INFRANODUS_API_KEY` is unset the destination reports `:stub` and the save
continues. Naming note: PR #3 used `jargon-insights` / `jargon:`; the product is Entailment, so
the defaults rename accordingly (configurable via env).

### 3. Git

After the vault write, a **local commit per save** in the vault's git repository:
`save(insight): {title}` with the note path. Never pushes; pushing belongs to the user's normal
sync flow. When the vault is not a git repo (or git identity is unset), the destination reports
`:skipped` and everything else still succeeds.

### 4. Webhook

Posts one JSON object to `JARGON_SAVE_WEBHOOK_URL`: the insight's `id`, `slug`, and `title`, the
note's `front_matter`, and its full `markdown`. It sends the saved note when there is one, so keys
other systems added (a writing score, relations) travel with it. The URL may carry a token, so
reports and logs name the receiving host only. A rejected or unreachable webhook reports
`:error` without affecting the other destinations.

### 5. Turtle

Writes `{slug}.ttl` beside `{slug}.md`: the note's front matter as RDF, described under RDF-star /
SHACL integration below. It is on whenever the vault is configured. Git commits the pair
together, and a writing score recorded later refreshes the file so it never lags the note.

### 6. Copy markdown

A control beside Save copies the note's markdown to the clipboard of the browser in use. It is
deliberately not a save destination: every destination fires on each save by default, and a
clipboard overwritten on every save would be a surprise.

### 7. More destinations (extension point)

The registry is the point: a destination is a new class plus a config line, with no changes to
the existing ones. Email is not built; the app has no mail delivery set up, and it waits for an
account to send from.

## Front matter contract (`type: insight`)

The note is a new vault artifact type, `insight`, approved by the schema owner in the design
interview. Schema-is-law applies: no invented keys, no omitted required keys. Values are written
so Bases infers the right column types (dates as `YYYY-MM-DD`, lists as YAML lists, links as
`[[wikilinks]]`).

| Key | Shape | Required | Feeds |
|---|---|---|---|
| `type: insight` | const | yes | artifact registry, Bases routing |
| `title` | the insight's title | yes | Bases title column; the filename is only the slug |
| `id` | insight nanoid | yes | identity across all destinations |
| `created` / `modified` | `YYYY-MM-DD` | yes | base fields; `modified` bumps on re-save |
| `status` | `active \| archive \| reference` | yes | base fields |
| `origin` | `entailment` | yes | provenance |
| `tags` | list, includes `insight`, `entailment` | yes | Bases tags |
| `style_guide` | `house-voice-canon \| google-developer \| asd-ste100 \| none` | yes | writing governance (insight notes are read by people → not registry-exempt) |
| `reader` | named person or role | yes | writing governance |
| `source` / `source_title` | URL / string | when article-backed | provenance |
| `evidence_label` | `PUBLIC-VERIFIED \| REPORTED \| COMPANY-ASSERTED \| DECK-ASSERTED` | yes | evidence trail (CLM→EVD→SRC walks) |
| `dkr_relations` | list of `{to, code, note}`; `code` from the closed 10-code vocabulary | optional | OKF/DKR typed edges; RDF-star projection |
| `sbpi_dimensions` | list, subset of the five permitted SBPI dimensions | optional | SBPI conditional logic — which score an insight bears on |
| `writing_score` | number 0–100, higher is better, or empty | key always present; empty until scored | the Jev writing checker's result; see Writing score |
| `writing_score_source` | `jev-checker-modernbert-v1`, or empty | key always present; set and cleared together with the score | which checker produced the score |

Permitted `sbpi_dimensions` values: `Content Strength`, `Narrative Ownership`,
`Distribution Power`, `Community Strength`, `Monetization Infrastructure`.

## Writing score

`writing_score` comes from the **Jev writing checker**, the ModernBERT-base ranking-loss encoder
from `projects/shur/jev-writing` (`PHASE2.md`, "shadow mode"). It is a local command-line tool:
no model API is called, and nothing goes through OpenRouter. `JevWritingScorer` wraps the command
named by `JEV_WRITING_SCORER_COMMAND`, pipes it the insight's own text as markdown, and reads
`writing_score` from the one JSON object it prints.

- **The checker defines the score.** It is `100 × (1 − mean send-back probability)` over the
  text's sentences, where the send-back probability is the encoder's estimate that an editor
  would return the sentence. That mapping lives in the checker, not in this app.
- **Use it to compare a draft with its rewrite.** The absolute number is not calibrated. It is
  not a pass or fail gate, and it is not shown to users as a grade; the app stores it in the
  note and displays it nowhere.
- **A score is stored with its source.** `writing_score_source` names the checker that gave it.
  The two are set together and cleared together.
- **Scoring can neither block nor fail a save.** A save writes the note and returns; a
  background job (`ScoreWritingJob`) then scores it, because a run takes several seconds. The
  quoted Evidence section is the source's writing and is not scored.
- **No score is a normal outcome.** If the command exits non-zero, runs past 20 seconds, prints
  invalid JSON, or returns a null score, both keys are stored empty and one warning is logged. A
  note therefore never keeps a score for text it no longer contains.
- **A recorded score is committed when the save was.** If the save committed the note to the
  vault repository, the job commits the score as `score(insight): {title}`. It never pushes.
- **Any general LLM judge needs approval first.** If one is ever added, it must come from a
  different model family than the one that wrote the text, and it is calibrated against Jonny's
  own edits. Ask before adding one.

## RDF-star / SHACL integration

- **Projection.** The front matter projects to triples. The insight is
  `https://totem.shur.ai/insights/{id}`, typed `shuriq:Insight`, in the existing `shuriq:`
  vocabulary (`https://shuriq.com/ns/`). Scalar keys become literal predicates and empty keys are
  left out. `dkr_relations` become triples with the relation `code` as predicate, each annotated
  through an **RDF-star quoted triple** with its `note` and the note's `evidence_label`. This is
  what lets the OKF export consume saved insights without a special case.
- **Names.** Predicates are the front-matter keys in lowerCamelCase (`shuriq:evidenceLabel`),
  singular for list keys (`shuriq:tag`). A relation's target is
  `https://totem.shur.ai/concepts/{slug of the linked note}`. Confirmed by Jonny on December 6,
  2026.
- **Closed relation vocabulary.** A relation whose code is not one of the ten is dropped from the
  export; no predicate is ever minted from a code.
- **Internal-only keys.** The `dkr_*` family is internal-only; the OKF export projection must
  provably drop it (existing vault rule, restated here because this spec writes `dkr_*` keys).
- **Validation.** The SHACL shape `shuriq:InsightShape` (`app/models/insight/insight_shape.ttl`)
  validates an exported insight: required properties present, datatypes correct, `status`,
  `style_guide`, `evidence_label` and `sbpi_dimensions` within their enumerations, the writing
  score within 0–100, and score and source set together. The app ships the shape and does not
  run it; the vault's shape-checking flow can pick it up.

## Behavior

- **UI:** Save button on the insight page with per-destination toggles reflecting what's
  configured; flash reports each destination's outcome in one line.
- **CLI:** `bin/rails insights:save[slug-or-nanoid]` with `--only=` / `--skip=`; exit non-zero
  only when every configured destination failed.
- **Idempotent:** vault file overwritten in place, `modified` bumped; InfraNodus update-in-place
  via the identity token; git commits only when the note content changed.
- **Failure isolation:** one destination's error never rolls back another's success; the
  aggregate result names what failed.
- **Nothing configured** → a single guidance message naming the env vars, no writes.

## Bulk save

A trail saves all of its insights in one run: `Trail#save_insights`, from the "Save this trail's
insights" button on the trail page (one background job) or `bin/rails 'trails:save[id]'`. A
trail's insights are the complete insights of the articles opened on it, the same set the
Negative Space Lens reads.

- **One insight at a time.** Each insight goes through the same registry as a single save, and
  its writing score is recorded straight after it. Queueing one checker run per insight would
  start many copies of the model at once.
- **Same identity, same commits.** Every note keeps its own `save(insight)` and `score(insight)`
  commits, so a bulk run and a single save leave the same history.
- **A failure does not stop the run.** The summary counts how many insights saved and how many
  had a failing destination.

Not built: bulk save for a query result set or the whole library. At library size the InfraNodus
destination needs batching first, because it reads the graph's statements once per insight.

## Deferrals

- Git push to a remote.
- Auto-suggesting `dkr_relations` from embeddings/InfraNodus at save time.
- Browser-extension capture endpoint (unchanged from the parent spec's deferral).

## Boundary

- **Owns:** the save fan-out, destination registry, note encoding, front matter contract,
  InfraNodus create-or-update, git commit, CLI + UI entry points.
- **Does not own:** insight creation or distillation (ingest pipeline), the vault's schema
  registry (this spec proposes one new type into it), OKF export machinery, SHACL engine, the
  Jev writing checker itself (this spec owns only how the app calls it and where its score is
  stored), Obsidian Sync or any sync mechanism itself.
- **Depends on:** `InfranodusClient` (extended in place), the insight's `slug`/`nanoid`
  identity, env-based configuration (`JARGON_VAULT_PATH`, `JARGON_VAULT_INSIGHTS_FOLDER`,
  `INFRANODUS_API_KEY`, `INFRANODUS_GRAPH_NAME`, `JEV_WRITING_SCORER_COMMAND`,
  `JARGON_SAVE_WEBHOOK_URL`). Secrets stay in `.env`, never logged or
  committed.
