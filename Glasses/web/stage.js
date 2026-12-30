// What is on the glasses. A scene has view() and any of enter, tap, swipe, tick,
// heard and close. Opening one puts it on top; a double tap takes it off.
import { sheets } from './pages.js'

const stack = []
let paint = () => {}

export const onDraw = job => { paint = job }
export const top = () => stack.at(-1)
export const draw = () => { if (stack.length) paint(top().view()) }

export function push(scene) {
  stack.push(scene)
  scene.enter?.()
  draw()
}
export function back() {
  if (stack.length < 2) return false
  stack.pop().close?.()
  draw()
  return true
}
export function replace(scene) {
  stack.pop()?.close?.()
  push(scene)
}
export function close() {
  while (stack.length > 1) stack.pop().close?.()
}

const clamp = (n, count) => Math.max(0, Math.min(n, count - 1))
export const clock = seconds => Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0')
export const time = at => new Date(at).toLocaleTimeString([], { hour:'numeric', minute:'2-digit' })

// rows() gives { name, detail, open }, read again on every draw.
export function menu({ title, meta = () => '', rows, footer = 'Swipe   ·   Tap to open   ·   Double tap back', at = 0 }) {
  return {
    view() {
      const all = rows()
      at = clamp(at, all.length)
      return { title, meta:meta(), list:{ labels:all.map(row => row.name), selected:at }, body:all[at].detail, footer }
    },
    swipe(step) { at = clamp(at + step, rows().length); draw() },
    tap() { rows()[at].open() },
  }
}

export const note = ({ title, body, footer = 'Double tap back', tap = back }) => ({ view:() => ({ title, body, footer }), tap })

// Pages through any text. Settle it later with show() to replace a waiting line.
export function reader({ title, meta = '', waiting = 'Opening…', footer = '', tap }) {
  let screens = null, at = 0
  const scene = {
    async show(text, heading = title, side = meta, does = footer) {
      const next = await sheets(text || ' ').catch(() => [{ body:'This text can’t be shown on G2.' }])
      title = heading
      meta = side
      footer = does
      screens = next
      at = 0
      if (top() === scene) draw()
    },
    wait(words) {
      waiting = words
      screens = null
      if (top() === scene) draw()
    },
    view() {
      if (!screens) return { title, meta, body:waiting, footer:'Double tap back' }
      const { body = '', tiles } = screens[at]
      const count = screens.length > 1 ? (at + 1) + ' / ' + screens.length : ''
      return {
        title, meta:[meta, count].filter(Boolean).join('   '), body, tiles,
        footer:[count && 'Swipe to read', footer, 'Double tap back'].filter(Boolean).join('   ·   '),
      }
    },
    swipe(step) {
      if (!screens) return
      at = clamp(at + step, screens.length)
      draw()
    },
    tap() { if (screens) tap?.() },
  }
  return scene
}
