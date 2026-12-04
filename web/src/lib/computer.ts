import { mockNui } from "./mock"
import type { NuiResult, Session } from "./types"

type Computer = {
  isReady: boolean
  supports?: (name: string) => boolean
  pickPhoto?: () => Promise<{ url: string; id: string } | null>
  storage?: {
    get: <T>(key: string, fallback: T, options: { scope: "character" }) => Promise<T>
    set: (key: string, value: unknown, options: { scope: "character" }) => Promise<boolean>
  }
  callServer: (name: string, data: unknown) => Promise<unknown>
  onMessage: (action: string, callback: (data: unknown) => void) => () => void
  window: { close: () => void }
}
declare global { interface Window { computer?: Computer } }

const previewComputer: Computer = {
  isReady: true,
  callServer: async (name, raw) => {
    const envelope = raw as { orgCode?: string; data?: Record<string, unknown> }
    return mockNui(name, { ...envelope.data, orgCode: envelope.orgCode })
  },
  onMessage: () => () => {},
  window: { close: () => {} },
}

export function whenComputer(): Promise<Computer> {
  if (window.computer?.isReady) return Promise.resolve(window.computer)
  if (new URLSearchParams(window.location.search).get("preview") === "1") return Promise.resolve(previewComputer)
  return new Promise((resolve) => window.addEventListener("computer:ready", (event) => resolve((event as CustomEvent<Computer>).detail), { once: true }))
}

export async function postComputer<T>(event: string, payload: Record<string, unknown> = {}, revision?: string): Promise<NuiResult<T>> {
  try {
    const computer = await whenComputer()
    const { orgCode, ...data } = payload
    const result = await computer.callServer(event, event === "session:get" ? {} : { orgCode, revision, data }) as NuiResult<T>
    if (!result || typeof result !== "object" || !("ok" in result)) return { ok: false, error: "Resposta inválida do servidor." }
    if (!result.ok && result.error === "stale_revision") window.dispatchEvent(new Event("org:stale-revision"))
    if (result.ok && event === "session:get") {
      const session = result.data as Session
      return { ok: true, data: { ...session, user: { name: session.user?.name || "Membro" }, staff: null, staffContext: null } as T }
    }
    return result
  } catch (error) {
    return { ok: false, error: error instanceof Error ? error.message : "Falha ao comunicar com o computador." }
  }
}
