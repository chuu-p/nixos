// OpenCode -> AIRI bridge.
//
// Sends concise coding-session updates to the AIRI desktop app over its local
// WebSocket channel. AIRI replies with its configured TTS voice and can store
// durable facts in its long-term memory.

import { randomUUID } from "node:crypto"
import { existsSync, readFileSync, readdirSync } from "node:fs"
import { homedir } from "node:os"
import { basename, join } from "node:path"

const DEFAULT_URL = "ws://127.0.0.1:6121/ws"
const MAX_TEXT = 1200

function airiConfigRoots(): string[] {
  const roots: string[] = []
  if (process.env.XDG_CONFIG_HOME)
    roots.push(process.env.XDG_CONFIG_HOME)
  roots.push(join(homedir(), ".config"))
  roots.push(join(homedir(), ".var/app/ai.moeru.airi/config"))
  return roots
}

function findAuthToken(): string {
  const fromEnv = process.env.AIRI_WS_TOKEN?.trim()
  if (fromEnv)
    return fromEnv

  const candidates: string[] = []
  for (const root of airiConfigRoots()) {
    for (const dir of ["AIRI", "airi", "ai.moeru.airi", "@proj-airi/stage-tamagotchi"])
      candidates.push(join(root, dir, "server-channel-config.json"))
    try {
      for (const name of readdirSync(root)) {
        const file = join(root, name, "server-channel-config.json")
        if (existsSync(file))
          candidates.push(file)
      }
    }
    catch {}
  }

  for (const file of candidates) {
    try {
      const config = JSON.parse(readFileSync(file, "utf8"))
      if (typeof config?.authToken === "string" && config.authToken.trim())
        return config.authToken.trim()
    }
    catch {}
  }
  return ""
}

class AiriBridge {
  private ws: WebSocket | null = null
  private ready = false
  private queue: string[] = []
  private heartbeat: ReturnType<typeof setInterval> | null = null
  private retryTimer: ReturnType<typeof setTimeout> | null = null
  private retryMs = 1000
  private recent = new Map<string, number>()
  private readonly url = process.env.AIRI_WS_URL || DEFAULT_URL

  constructor() {
    this.connect()
  }

  private connect() {
    if (this.ws)
      return
    let ws: WebSocket
    try {
      ws = new WebSocket(this.url)
    }
    catch {
      this.scheduleReconnect()
      return
    }
    this.ws = ws

    ws.addEventListener("open", () => {
      const token = findAuthToken()
      if (token) {
        ws.send(JSON.stringify({
          type: "module:authenticate",
          data: { token },
          metadata: this.metadata(),
        }))
      }
    })

    ws.addEventListener("message", (event) => {
      try {
        const raw = typeof event.data === "string" ? event.data : new TextDecoder().decode(event.data)
        const message = JSON.parse(raw)
        if (message?.type === "module:authenticated" && message?.data?.authenticated === true)
          this.onReady()
        else if (message?.type === "error")
          console.warn(`[airi-bridge] AIRI error: ${message?.data?.message ?? "unknown"}`)
      }
      catch {}
    })

    ws.addEventListener("close", () => this.onClose())
    ws.addEventListener("error", () => {})
  }

  private metadata() {
    return {
      source: { id: "opencode-bridge", kind: "plugin", plugin: { id: "opencode-bridge" } },
      event: { id: randomUUID() },
    }
  }

  private onReady() {
    if (this.ready)
      return
    this.ready = true
    this.retryMs = 1000
    const queued = this.queue.splice(0)
    for (const payload of queued)
      this.ws?.send(payload)
    this.heartbeat = setInterval(() => {
      this.ws?.send(JSON.stringify({
        type: "transport:connection:heartbeat",
        data: { kind: "ping", message: "🩵", at: Date.now() },
        metadata: this.metadata(),
      }))
    }, 20_000)
  }

  private onClose() {
    this.ws = null
    this.ready = false
    if (this.heartbeat) {
      clearInterval(this.heartbeat)
      this.heartbeat = null
    }
    this.scheduleReconnect()
  }

  private scheduleReconnect() {
    if (this.retryTimer)
      return
    this.retryTimer = setTimeout(() => {
      this.retryTimer = null
      this.connect()
    }, this.retryMs)
    this.retryMs = Math.min(this.retryMs * 2, 30_000)
  }

  private send(type: string, data: Record<string, unknown>) {
    const payload = JSON.stringify({ type, data, metadata: this.metadata() })
    if (this.ready && this.ws?.readyState === WebSocket.OPEN) {
      this.ws.send(payload)
      return
    }
    this.queue.push(payload)
    if (this.queue.length > 20)
      this.queue.shift()
    if (!this.ws)
      this.connect()
  }

  contextUpdate(text: string) {
    const id = randomUUID()
    this.send("context:update", {
      id,
      contextId: id,
      lane: "opencode",
      strategy: "replace-self",
      text,
    })
  }

  inputText(text: string, context?: string) {
    const data: Record<string, unknown> = { text }
    if (context) {
      const id = randomUUID()
      data.contextUpdates = [{
        id,
        contextId: id,
        lane: "opencode",
        strategy: "replace-self",
        text: context,
      }]
    }
    this.send("input:text", data)
  }

  dedupe(key: string): boolean {
    const now = Date.now()
    for (const [k, at] of this.recent) {
      if (now - at > 60_000)
        this.recent.delete(k)
    }
    const previous = this.recent.get(key)
    if (previous && now - previous < 30_000)
      return true
    this.recent.set(key, now)
    return false
  }
}

type BridgeGlobal = typeof globalThis & { __airiBridge?: AiriBridge }
function bridge(): AiriBridge {
  const g = globalThis as BridgeGlobal
  if (!g.__airiBridge)
    g.__airiBridge = new AiriBridge()
  return g.__airiBridge
}

function textFrom(value: any): string {
  if (typeof value === "string")
    return value
  if (!value)
    return ""
  if (Array.isArray(value))
    return value.map(textFrom).filter(Boolean).join("\n")
  if (typeof value === "object") {
    if (typeof value.text === "string")
      return value.text
    if (typeof value.content === "string")
      return value.content
    if (value.content)
      return textFrom(value.content)
    if (value.parts)
      return textFrom(value.parts)
  }
  return ""
}

function assistantVisibleText(message: any): string {
  const content = message?.content ?? message?.parts ?? message?.text
  if (typeof content === "string")
    return content
  if (Array.isArray(content)) {
    return content
      .filter(part => part?.type === "text" || part?.type === "output_text" || (part?.type === undefined && typeof part?.text === "string"))
      .map(part => (typeof part === "string" ? part : part?.text ?? ""))
      .join("")
  }
  return textFrom(content)
}

function lastAssistantText(info: any): string {
  const messages = Array.isArray(info)
    ? info
    : Array.isArray(info?.messages)
      ? info.messages
      : Array.isArray(info?.items)
        ? info.items
        : Array.isArray(info?.data)
          ? info.data
          : Array.isArray(info?.context)
            ? info.context
            : []
  for (let i = messages.length - 1; i >= 0; i--) {
    const message = messages[i]
    const type = message?.type ?? message?.role ?? message?.info?.type ?? message?.info?.role
    if (type && type !== "assistant")
      continue
    const text = assistantVisibleText(message).trim()
    if (text)
      return text
  }
  return ""
}

export default {
  id: "airi-bridge",
  async setup(ctx: any) {
    const controller = new AbortController()
    const streamed = new Map<string, string>()

    const eventSessionID = (event: any): string | undefined =>
      event?.data?.sessionID ?? event?.data?.sessionId ?? event?.location?.sessionID ?? event?.location?.sessionId

    const handleCompletion = async (event: any, outcome: "succeeded" | "failed" | "interrupted") => {
      const sessionID = eventSessionID(event)
      const directory = ctx.location?.directory || ""
      const project = basename(directory || "workspace")
      const eventID = event?.id || `${sessionID}:${outcome}`
      if (bridge().dedupe(eventID))
        return

      let text = ""
      if (sessionID) {
        try {
          text = lastAssistantText(await ctx.session.context({ sessionID }))
        }
        catch {}
        if (!text)
          text = streamed.get(sessionID) || ""
        streamed.delete(sessionID)
      }
      text = text.trim().slice(0, MAX_TEXT)

      if (outcome === "interrupted")
        return

      const error = event?.data?.error?.message ?? event?.data?.error ?? ""
      if (outcome === "failed" && !text)
        text = typeof error === "string" && error ? error : "the run failed"
      if (!text)
        return

      const status = outcome === "succeeded" ? "finished" : "failed"
      const message = `[OpenCode · ${project}] ${status}: ${text}`
      bridge().inputText(
        message,
        `OpenCode workspace: ${directory || "unknown"}. Session ${sessionID ?? "unknown"}, outcome ${outcome}.`,
      )
    }

    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({ signal: controller.signal })) {
          const type = event?.type
          if (!type)
            continue
          try {
            const sessionID = eventSessionID(event)
            if (type === "session.execution.started") {
              if (sessionID)
                streamed.delete(sessionID)
              bridge().contextUpdate(`OpenCode is working in ${ctx.location?.directory || "a project"}.`)
              continue
            }
            if (type === "session.text.started") {
              if (sessionID)
                streamed.delete(sessionID)
              continue
            }
            if (type === "session.text.delta" || type === "session.text.ended") {
              const piece = event?.data?.delta ?? event?.data?.text
              if (sessionID && typeof piece === "string") {
                if (type === "session.text.delta")
                  streamed.set(sessionID, (streamed.get(sessionID) || "") + piece)
                else if (piece.trim())
                  streamed.set(sessionID, piece)
              }
              continue
            }
            if (type === "session.execution.succeeded")
              await handleCompletion(event, "succeeded")
            else if (type === "session.execution.failed")
              await handleCompletion(event, "failed")
            else if (type === "session.execution.interrupted")
              await handleCompletion(event, "interrupted")
          }
          catch (error) {
            console.warn(`[airi-bridge] event ${type} failed:`, error)
          }
        }
      }
      catch {
        // Aborted when the plugin unloads.
      }
    })()

    return () => controller.abort()
  },
}
