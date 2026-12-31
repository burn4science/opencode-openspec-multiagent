// ~/.config/opencode/plugins/mistral-models.ts
//
// Global OpenCode plugin: keeps the "mistral" provider's model list in sync
// with the live Mistral API (GET https://api.mistral.ai/v1/models), so /models
// always offers exactly the models this account can actually use.
//
// How it works:
//   - Fetches the model inventory at startup and every REFRESH_INTERVAL_MS.
//   - Replaces the provider's whole inventory with the chat-capable models
//     the API reports right now, so retired models disappear from selection.
//   - Merges each live model with its models.dev catalog entry when one
//     exists (OpenCode loads models.dev data at runtime). The catalog keeps
//     community-maintained metadata Mistral's API does not publish: per-token
//     costs for session spend estimates, output token limits, compatibility
//     flags, variants, and display names. The API stays authoritative for
//     validity, context length, capabilities, and deprecation status.
//   - Alias entries (ids listed in another model's "aliases") are named by
//     their own id when the catalog has no entry, keeping the picker
//     unambiguous; they are valid request IDs.
//   - On refresh failure the last successful inventory is kept. Before the
//     first successful sync, the models configured in opencode.json remain
//     selectable as a fallback.
//
// Requires the "mistral" provider in ~/.config/opencode/opencode.json
// (package, baseURL, credential). The API key is resolved from the connected
// Mistral account (/connect) with MISTRAL_API_KEY as a fallback.

import { Model, Plugin, Provider } from "@opencode/plugin"

const PROVIDER_ID = Provider.ID.make("mistral")
const MODELS_URL = "https://api.mistral.ai/v1/models"
const REFRESH_INTERVAL_MS = 5 * 60_000
const REQUEST_TIMEOUT_MS = 20_000

interface MistralCapabilities {
  completion_chat?: boolean
  function_calling?: boolean
  vision?: boolean
  audio?: boolean
}

interface MistralModel {
  id: string
  name?: string | null
  created?: number | null
  max_context_length?: number | null
  aliases?: string[] | null
  deprecation?: unknown
  capabilities?: MistralCapabilities | null
}

interface MistralModelsResponse {
  data?: MistralModel[] | null
}

interface LiveInventory {
  models: MistralModel[]
  aliasIds: ReadonlySet<string>
}

// Live ids with the models.dev catalog entry as the base; the API refines it.
function toModelInfo(
  model: MistralModel,
  aliasIds: ReadonlySet<string>,
  catalog: Model.Info | undefined,
): Model.Info {
  const capabilities = model.capabilities ?? {}
  const input: string[] = ["text"]
  if (capabilities.vision) input.push("image")
  if (capabilities.audio) input.push("audio")
  const base = catalog ?? Model.Info.default(PROVIDER_ID, Model.ID.make(model.id))
  const apiName = aliasIds.has(model.id) || !model.name ? model.id : model.name
  const catalogReleased = catalog?.time.released ?? 0
  return {
    ...base,
    name: catalog?.name ?? apiName,
    capabilities: {
      tools: capabilities.function_calling ?? false,
      input,
      output: ["text"],
    },
    status: model.deprecation ? "deprecated" : "active",
    time: { released: catalogReleased > 0 ? catalogReleased : (model.created ?? 0) },
    limit: {
      ...base.limit,
      context: model.max_context_length ?? base.limit.context,
    },
  }
}

async function fetchLiveInventory(apiKey: string): Promise<LiveInventory> {
  const response = await fetch(MODELS_URL, {
    headers: { Authorization: `Bearer ${apiKey}` },
    signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
  })
  if (!response.ok) {
    throw new Error(`GET ${MODELS_URL} failed with HTTP ${response.status}`)
  }
  const payload = (await response.json()) as MistralModelsResponse
  const models = (payload.data ?? []).filter(
    (model) => model.capabilities?.completion_chat === true,
  )
  if (models.length === 0) {
    throw new Error("Mistral /v1/models returned no chat-capable models")
  }
  const aliasIds = new Set(models.flatMap((model) => model.aliases ?? []))
  return { models, aliasIds }
}

export default Plugin.define({
  id: "mistral-models",
  async setup(ctx) {
    const resolveApiKey = async (): Promise<string | undefined> => {
      const connection = await ctx.integration.connection.active("mistral")
      if (connection) {
        const credential = await ctx.integration.connection.resolve(connection)
        if (credential?.type === "key" && credential.key) return credential.key
      }
      return process.env.MISTRAL_API_KEY || undefined
    }

    const source: LiveInventory = { models: [], aliasIds: new Set() }

    const sync = async (): Promise<void> => {
      const apiKey = await resolveApiKey()
      if (!apiKey) {
        throw new Error("no Mistral API key available (connect Mistral via /connect or set MISTRAL_API_KEY)")
      }
      const inventory = await fetchLiveInventory(apiKey)
      source.models = inventory.models
      source.aliasIds = inventory.aliasIds
      await ctx.provider.reload()
    }

    // Initial sync; on failure the models configured in opencode.json stay selectable.
    try {
      await sync()
    } catch (error) {
      console.error("[mistral-models] initial sync failed, keeping configured models:", error)
    }

    // Registered after the initial sync so the first registry read is already complete.
    // Replayed on every reload: the captured live list is merged with the
    // then-current models.dev catalog entries, which carry cost data,
    // output limits, and compatibility flags.
    await ctx.provider.transform((editor) => {
      if (source.models.length === 0) return
      const record = editor.get("mistral")
      if (!record) return
      const merged = source.models.map((model) =>
        toModelInfo(model, source.aliasIds, record.models.get(model.id)),
      )
      editor.models.set("mistral", merged)
    })

    const timer = setInterval(() => {
      void sync().catch((error) => {
        console.error("[mistral-models] refresh failed, keeping last inventory:", error)
      })
    }, REFRESH_INTERVAL_MS)

    return () => clearInterval(timer)
  },
})
