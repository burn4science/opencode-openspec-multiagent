---
name: context7
description: "Fetch up-to-date code documentation via Context7 REST API. Use when needing current docs, framework patterns, syntax or code examples for any library or Python package. Do NOT use for general programming concepts, code review or debugging logic."
compatibility: "Requires curl or fetch, jq."
metadata:
  version: 2.0.0
  repository: https://playbooks.com/skills/dirnbauer/webconsulting-skills/context7
  author: Kurt Dirnbauer, mod by Stefan Grandl
license: "MIT"
allowed-tools:
  - "Bash(curl:*)"
  - "Bash(jq:*)"
  - "Read"
  - TodoWrite
---

# Context7 Documentation Lookup Skill

Fetch current code library or package documentation, API references, and code examples via the Context7 REST API (v2).

## When to Use

Use this skill when the user asks about library APIs, framework patterns, or version-specific behavior. Trigger on:

- User asks about code to the latest libraries, packages, tools, APIs or framework patterns (in any coding language)
- Import statements suggest documentation needs: `import`, `require`, `from` followed by a library name
- Questions about specific library or package versions or migration
- Need for official documentation patterns vs generic solutions
- "How do I use package X?", "What's the API for Y?"

## When NOT to Use

Do NOT use this skill for:

- General programming concepts (closures, recursion, design patterns)
- Code review or refactoring tasks
- Debugging business logic
- Writing scripts from scratch without library-specific questions

## Authentication

API keys start with `ctx7sk` prefix. Pass via `Authorization: Bearer` header.

If `CONTEXT7_API_KEY` is set in the environment, always include it:

```bash
-H "Authorization: Bearer $CONTEXT7_API_KEY"
```

Without a key the API still works but is rate-limited (anonymous tier).

## Workflow

### Step 1: Search for Library ID

The v2 search endpoint requires **both** `libraryName` and `query` parameters:

```bash
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/libs/search?libraryName=react&query=how+to+use+hooks" | jq '.results[0:3]'
```

Example result / expected output:

```json
{
  "id": "/facebook/react",
  "title": "React",
  "totalSnippets": 2500,
  "trustScore": 10
}
```

### Step 2: Fetch Documentation

```bash
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=<library-id>&query=<question>&type=txt"
```

**Parameters:**
- `libraryId`: Library ID from search results (e.g., `/facebook/react`)
- `query`: Your specific question or task — used for LLM-powered relevance ranking (**required**)
- `type`: `txt` (default, human-readable) or `json` (structured with codeSnippets/infoSnippets)

**Version pinning (optional):**
- `/facebook/react/v18.2.0` — slash syntax
- `/facebook/react@v18.2.0` — @ syntax

**Examples:**

```bash
# Get React hooks documentation
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/facebook/react&query=how+to+use+hooks&type=txt"

# Get Next.js routing docs
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/vercel/next.js&query=routing+and+navigation&type=txt"

# Get structured JSON response
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/vercel/next.js&query=app+router+middleware&type=json" | jq '.codeSnippets[0:2]'
```

### Step 3: Apply to User's Question

Use the returned documentation to:
1. Provide accurate, version-specific answers
2. Show official code patterns and examples
3. Reference correct API signatures
4. Include relevant caveats or deprecations

## Common Library IDs

| Library | ID |
|---------|-----|
| React | `/facebook/react` |
| Next.js | `/vercel/next.js` |
| Vue.js | `/vuejs/vue` |
| Prisma | `/prisma/prisma` |
| Laravel | `/laravel/laravel` |
| Symfony | `/symfony/symfony` |
| TYPO3 | `/typo3/typo3` |
| Tailwind CSS | `/tailwindlabs/tailwindcss` |
| TypeScript | `/microsoft/typescript` |
| BentoML | `/bentoml/bentoml` |
| Python | `/python/cpython` |
| Pytest Asyncio | `/pytest-dev/pytest-asyncio` |
| LlamaParse | /websites/developers_llamaindex_ai_python_cloud` |

## Response Types

| `type` | Use For |
|--------|---------|
| `txt` | Plain text with code blocks — easy to read and paste (default) |
| `json` | Structured with `codeSnippets[]` and `infoSnippets[]` — useful for programmatic use |

## Example Workflow

```bash
# User asks: "How do I use React hooks?"

# Step 1: Search for React (both params required)
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/libs/search?libraryName=react&query=how+to+use+hooks" | jq '.results[0]'
# Output shows: id: /facebook/react

# Step 2: Fetch hooks docs
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/facebook/react&query=how+to+use+hooks&type=txt"

# Step 3: Use the returned documentation to answer
```

## TYPO3 Documentation Lookup

For TYPO3-specific documentation:

```bash
# Search for TYPO3
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/libs/search?libraryName=typo3&query=data+handler" | jq '.results[0:3]'

# Get DataHandler docs
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/typo3/typo3&query=DataHandler+usage&type=txt"

# Get Fluid ViewHelper docs
curl -s \
  -H "Authorization: Bearer $CONTEXT7_API_KEY" \
  "https://context7.com/api/v2/context?libraryId=/typo3/typo3&query=Fluid+ViewHelper&type=txt"
```

## Error Handling

| Error | Cause | Fix |
|-------|-------|-----|
| `validation_error: Query is required` | Missing `query` param on search | Add `&query=your+question` |
| `validation_error: Library name is required` | Missing `libraryName` param | Add `&libraryName=name` |
| `invalid_api_key` | Bad or missing API key | Check `$CONTEXT7_API_KEY` starts with `ctx7sk` |
| `library_not_found` | Wrong library ID | Re-run search to get correct ID |
| `rate_limit_exceeded` | Anonymous tier limit hit | Add API key header |
| `library_redirected` | Library moved | Use `redirectUrl` from response |

General checklist:
1. Verify `jq` and `curl` are installed
2. Check `$CONTEXT7_API_KEY` is exported and starts with `ctx7sk`
3. Both `libraryName` and `query` are required for search
4. `libraryId` and `query` are required for context fetch
5. Check network connectivity

## Edge cases:

Do not process old v1 endpoints (`/api/v1/search`, `/api/v1/docs`), they no longer work.

## MCP Alternative

If you have the Context7 MCP server configured, you can use it directly. But prefer to use the programmatic API for token efficiency.

```json
{
  "mcpServers": {
    "context7": {
      "command": "npx",
      "args": ["-y", "@context7/mcp-server"],
      "env": {
        "CONTEXT7_API_KEY": "your-ctx7sk-key-here"
      }
    }
  }
}
```

## Notes

- **API version**: This skill uses the **v2** API (`/api/v2/`). The old v1 endpoints (`/api/v1/search`, `/api/v1/docs`) no longer work.
- **Both params required**: The v2 search requires `libraryName` AND `query`. Context fetch requires `libraryId` AND `query`.
- **API key**: Use `$CONTEXT7_API_KEY` env var with `Authorization: Bearer` header for higher rate limits.
- **No persistent context overhead**: Uses REST API directly
- **Topic filtering**: The `query` param acts as the topic filter — be specific for better results
- **Search first**: Always search to find the correct library ID
- **Fresh data**: Results are not cached; each call fetches fresh data

---

## Credits & Attribution

This skill is based on the excellent work by
**[Netresearch DTT GmbH](https://www.netresearch.de/)**.

Original repository: https://github.com/netresearch/context7-skill
