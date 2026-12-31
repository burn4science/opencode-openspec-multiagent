// ~/.config/opencode/plugins/ollama-cloud-models.ts
//
// Global OpenCode plugin: keeps the "ollama-cloud" provider's model list in
// sync with the live Ollama Cloud API (GET https://ollama.com/v1/models), so
// /models never offers models the account cannot actually serve.
//
// Background: OpenCode's official dynamic discovery covers local Ollama only
// (opencode.provider.ollama probes a local /api/tags). The hosted Ollama
// Cloud provider gets a static models.dev catalog, which drifts out of sync
// with the models the API actually lists (e.g. retired deepseek-v4-flash,
// glm-5.1, kimi-k2.5 entries kept showing long after removal).
//
// How it works:
//   - Fetches the model list at startup and every REFRESH_INTERVAL_MS.
//   - Ollama Cloud's /v1/models returns ids and creation dates only, so live
//     ids are merged with the catalog entries OpenCode already has
//     (preserving their context limits, capabilities, and costs). Models
//     unknown to the catalog get OpenCode's fallback metadata. Catalog
//     entries the API no longer lists are removed from selection.
//   - On refresh failure the last successful inventory is kept. Before the
//     first successful sync, the catalog models remain selectable.
//
// Requires the "ollama-cloud" integration (connected via /connect). The API
// key is resolved from that connection, with OLLAMA_API_KEY as a fallback.

import { Model, Plugin, Provider } from "@opencode/plugin"

const PROVIDER_ID = Provider.ID.make("ollama-cloud")
const MODELS_URL = "https://ollama.com/v1/models"
const REFRESH_INTERVAL_MS = 5 * 60_000
const REQUEST_TIMEOUT_MS = 20_000

interface OllamaCloudModel {
  id: string
  created?: number | null
}

interface OllamaCloudModelsResponse {
  data?: OllamaCloudModel[] | null
}

async function fetchLiveModels(apiKey: string): Promise<OllamaCloudModel[]> {
  const response = await fetch(MODELS_URL, {
    headers: { Authorization: `Bearer ${apiKey}` },
    signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
  })
  if (!response.ok) {
    throw new Error(`GET ${MODELS_URL} failed with HTTP ${response.status}`)
  }
  const payload = (await response.json()) as OllamaCloudModelsResponse
  const models = (payload.data ?? []).filter((model) => typeof model.id === "string" && model.id.length > 0)
  if (models.length === 0) {
    throw new Error("Ollama Cloud /v1/models returned no models")
  }
  return models
}

export default Plugin.define({
  id: "ollama-cloud-models",
  async setup(ctx) {
    const resolveApiKey = async (): Promise<string | undefined> => {
      const connection = await ctx.integration.connection.active("ollama-cloud")
      if (connection) {
        const credential = await ctx.integration.connection.resolve(connection)
        if (credential?.type === "key" && credential.key) return credential.key
      }
      return process.env.OLLAMA_API_KEY || undefined
    }

    const source = { models: [] as OllamaCloudModel[] }

    const sync = async (): Promise<void> => {
      const apiKey = await resolveApiKey()
      if (!apiKey) {
        throw new Error("no Ollama Cloud API key available (connect Ollama Cloud via /connect or set OLLAMA_API_KEY)")
      }
      source.models = await fetchLiveModels(apiKey)
      await ctx.provider.reload()
    }

    // Initial sync; on failure the catalog models stay selectable.
    try {
      await sync()
    } catch (error) {
      console.error("[ollama-cloud-models] initial sync failed, keeping catalog models:", error)
    }

    // Registered after the initial sync so the first registry read is already complete.
    // Replayed on every reload, merging the captured live list with the
    // then-current catalog metadata.
    await ctx.provider.transform((editor) => {
      if (source.models.length === 0) return
      const record = editor.get("ollama-cloud")
      if (!record) return
      const merged = source.models.map((live) => {
        const catalog = record.models.get(live.id)
        if (catalog) return catalog
        return {
          ...Model.Info.default(PROVIDER_ID, Model.ID.make(live.id)),
          time: { released: live.created ?? 0 },
        }
      })
      editor.models.set("ollama-cloud", merged)
    })

    const timer = setInterval(() => {
      void sync().catch((error) => {
        console.error("[ollama-cloud-models] refresh failed, keeping last inventory:", error)
      })
    }, REFRESH_INTERVAL_MS)

    return () => clearInterval(timer)
  },
})
