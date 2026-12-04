import { useEffect, useState } from "react"
import { whenComputer } from "@/lib/computer"
import { initials } from "@/lib/format"

const KEY = "profilePhoto"
const SCOPE = { scope: "character" } as const
type Photo = { id: string; url: string }

function validPhoto(value: unknown): value is Photo {
  if (!value || typeof value !== "object") return false
  const photo = value as Partial<Photo>
  return typeof photo.id === "string" && photo.id.length > 0 && typeof photo.url === "string" && photo.url.length > 0
}

export function ComputerPhoto({ name }: { name: string }) {
  const [photo, setPhoto] = useState<Photo | null>(null)
  const [failedUrl, setFailedUrl] = useState("")
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(true)
  const [message, setMessage] = useState("")

  useEffect(() => {
    let live = true
    void (async () => {
      try {
        const computer = await whenComputer()
        if (!computer.storage) throw new Error()
        const stored = await computer.storage.get<unknown>(KEY, null, SCOPE)
        if (live && validPhoto(stored)) setPhoto(stored)
      } catch {
        if (live) setMessage("Não foi possível carregar a preferência de foto.")
      } finally {
        if (live) setBusy(false)
      }
    })()
    return () => { live = false }
  }, [])

  const choose = async () => {
    setBusy(true); setMessage("")
    try {
      const computer = await whenComputer()
      if (!computer.pickPhoto || (computer.supports && !computer.supports("pickPhoto"))) {
        setMessage("Fotos está indisponível neste computador.")
        return
      }
      let selected: Photo | null
      try { selected = await computer.pickPhoto() } catch {
        setMessage("Não foi possível abrir Fotos neste computador.")
        return
      }
      if (selected === null) { setMessage("Seleção cancelada."); return }
      if (!validPhoto(selected)) { setMessage("Não foi possível usar esta foto."); return }
      if (!computer.storage || !await computer.storage.set(KEY, selected, SCOPE)) {
        setMessage("Não foi possível salvar a preferência de foto.")
        return
      }
      setFailedUrl(""); setPhoto(selected); setMessage("Foto atualizada para este app.")
    } catch { setMessage("Não foi possível salvar a preferência de foto.") }
    finally { setBusy(false) }
  }

  const remove = async () => {
    setBusy(true); setMessage("")
    try {
      const computer = await whenComputer()
      if (!computer.storage || !await computer.storage.set(KEY, null, SCOPE)) {
        setMessage("Não foi possível remover a preferência de foto.")
        return
      }
      setPhoto(null); setFailedUrl(""); setMessage("Foto removida deste app.")
    } catch { setMessage("Não foi possível remover a preferência de foto.") }
    finally { setBusy(false) }
  }

  return <div className="computer-photo">
    <button type="button" className="avatar computer-photo-trigger" aria-label="Foto do perfil neste app" aria-expanded={open} onClick={() => setOpen(!open)}>
      {photo && failedUrl !== photo.url ? <img referrerPolicy="no-referrer" src={photo.url} alt="" onError={() => { setFailedUrl(photo.url); setMessage(current => current === "Foto atualizada para este app." ? "" : current) }} /> : initials(name)}
    </button>
    {open ? <div className="computer-photo-menu">
      <strong>Foto neste app</strong>
      <p>Esta é uma preferência deste app para seu personagem.</p>
      {photo && failedUrl === photo.url ? <p role="status">A preferência foi salva, mas não foi possível carregar a foto. As iniciais estão em uso.</p> : null}
      <button type="button" disabled={busy} onClick={() => void choose()}>{photo ? "Trocar foto" : "Escolher foto"}</button>
      {photo ? <button type="button" disabled={busy} onClick={() => void remove()}>Remover foto</button> : null}
      {message ? <p role="status">{message}</p> : null}
    </div> : null}
  </div>
}
