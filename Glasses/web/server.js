// Talks to the ClawLens plugin on this person's own OpenClaw, and links these
// glasses to it. setup.mjs writes the address when it builds the app.
import { address } from './address.js'
import { back, draw, push, top } from './stage.js'
import { save, state } from './store.js'

export class Unlinked extends Error {}
export const host = address && new URL(address).host

export async function call(path, { post = false, json, audio, file = false } = {}) {
  if (!address) throw new Error('Run setup on the computer with OpenClaw to use this.')
  if (!state.token) {
    const bytes = crypto.getRandomValues(new Uint8Array(32))
    state.token = btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '')
    await save()
  }
  const headers = { Authorization:'Bearer ' + state.token }
  if (json) headers['Content-Type'] = 'application/json'
  if (audio) headers['Content-Type'] = 'audio/wav'
  let answer, value
  try {
    answer = await fetch(address + '/clawlens-g2' + path, {
      method:post ? 'POST' : 'GET', headers, body:audio ?? (json && JSON.stringify(json)),
      cache:'no-store', signal:AbortSignal.timeout(file ? 120_000 : 25_000),
    })
    if (file && answer.ok) return await answer.blob()
    value = await answer.text()
  } catch {
    throw new Error('Can’t reach your computer. Check that it’s awake and that Tailscale is on, there and on this phone.')
  }
  if (answer.status === 401) throw new Unlinked('These glasses aren’t linked yet.')
  if (answer.status === 503) throw new Error('OpenClaw is starting. Try again in a moment.')
  try { value = JSON.parse(value) } catch { throw new Error('OpenClaw answered without ClawLens. Run setup again on your computer.') }
  if (!answer.ok) throw new Error(value.error ?? 'OpenClaw refused this.')
  return value
}

export async function unlink() {
  await call('/unlink', { post:true }).catch(error => { if (!(error instanceof Unlinked)) throw error })
  state.token = ''
  state.linked = false
  await save()
}

// Shows the same six characters setup prints. Pressing Enter there links G2.
export function linking(then) {
  let code = '', words = 'Contacting your computer…', open = true
  async function check() {
    try {
      const request = await call('/link', { post:true })
      if (!open) return
      if (request.state === 'linked') {
        state.linked = true
        await save()
        if (top() === scene) back()
        return then?.()
      }
      code = request.code ?? ''
      if (!code) words = 'Another pair of glasses is waiting to link. Trying again…'
    } catch (error) {
      code = ''
      words = error.message
    }
    if (!open) return
    if (top() === scene) draw()
    setTimeout(check, 1500)
  }
  const scene = {
    enter:() => void check(),
    close() { open = false },
    view:() => ({
      title:'Link to OpenClaw', footer:'Double tap to skip for now',
      body:code ? `${[...code].join('  ')}\n\nSame characters on your computer? Press Enter there.\n\n` +
        'Nothing there? Run setup.mjs again.' : words,
    }),
  }
  return scene
}

// Shows a problem on G2, or the link code if that's what is missing.
export function trouble(error, title, again) {
  if (error instanceof Unlinked) return push(linking(again))
  push({ view:() => ({ title, body:error.message, footer:'Tap to try again   ·   Double tap back' }), tap() { back(); again() } })
}
