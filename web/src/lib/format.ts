export function money(value: unknown) {
  return new Intl.NumberFormat("pt-BR", { style: "currency", currency: "BRL" }).format(Number(value) || 0)
}

export function dateTime(value: unknown) {
  if (value == null || value === "") return "\u2014"
  const text = String(value).trim()
  const numeric = /^\d+(?:\.\d+)?$/.test(text) ? Number(text) : null
  // Database adapters can return Unix timestamps in seconds or milliseconds.
  const date = numeric !== null
    ? new Date(numeric < 100_000_000_000 ? numeric * 1000 : numeric)
    : new Date(text)
  return Number.isNaN(date.getTime()) ? "\u2014" : date.toLocaleString("pt-BR", { dateStyle: "short", timeStyle: "short" })
}

export function initials(name: string) {
  return name.split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part[0]).join("").toUpperCase() || "MZ"
}

export function maskCitizenId(value?: string | null) {
  if (!value) return "—"
  return value.length <= 5 ? value : `${value.slice(0, 3)}•••${value.slice(-2)}`
}

export function hasAny(values: string[] | undefined, candidates: string[]) {
  if (!values) return false
  return candidates.some((candidate) => values.includes(candidate))
}
