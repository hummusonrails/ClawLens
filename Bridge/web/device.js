// Loaded only by an explicitly paired display. The audience page never loads
// the optional Even module. This adapter uses no device storage or microphone.
import {
  CreateStartUpPageContainer, RebuildPageContainer, TextContainerProperty,
  OsEventTypeList as Gesture, waitForEvenAppBridge
} from './even.js'

import { getTextWidth, measureTextWrap, pxTruncate } from './pretext.js'

const clock = n => Math.floor(n / 60) + ':' + String(n % 60).padStart(2, '0')

export function layout(view) {
  function row(id, name, x, y, w, h, content, style = {}) {
    return new TextContainerProperty({
      containerID:id, containerName:name, xPosition:x, yPosition:y, width:w, height:h,
      isEventCapture:0, paddingLength:2, textColor:4, zOrderIndex:id, content, ...style
    })
  }
  const cue = view.kind === 'cues' || view.kind === 'slides'
  const timer = view.seconds || view.kind === 'timer' || view.tap === 'Restart'
  const number = (view.at + 1) + ' / ' + view.count
  const meta = view.kind === 'offline' ? '○' : timer ? clock(view.seconds) + (view.count > 1 ? '    ·    ' + number : '') : number
  const prefix = view.kind === 'checklist' ? (view.done ? '■   ' : '□   ') : view.kind === 'menu' ? '▶   ' : ''
  const action = { Next:'for next card', Tools:'for tools', Question:'for question' }
  const hint = view.kind === 'offline' ? 'Waiting for the board' : 'Tap ' + (action[view.tap] || 'to ' + view.tap.toLowerCase()) +
    (view.count > 1 ? '    ·    Swipe to move' : '') +
    '    ·    2× ' + (view.kind === 'menu' ? 'to exit' : 'for tools')

  // Fit G2's fixed 27 px lines. Keep short cues low and the audience in view.
  const margin = 16, width = 576 - 2 * margin
  let body = prefix + view.text
  let measured = measureTextWrap(body, width - 8).height
  if (measured > 7 * 27) {
    // A few very wide words can waste half a line at every natural break.
    // Force glyph boundaries only if ordinary wrapping would lose text.
    const lines = ['']
    for (const letter of body) {
      const end = lines.length - 1
      if (getTextWidth(lines[end] + letter) > width - 12) lines.push(letter)
      else lines[end] += letter
    }
    body = lines.join('\n')
    measured = lines.length * 27
  }
  const compact = measured > 135
  const gap = compact ? 6 : 24
  const showHint = measured <= 7 * 27
  const bodyHeight = measured + 5
  const space = 288 - 32 - (showHint ? 32 + gap : 0) - gap - bodyHeight
  const top = cue ? Math.max(0, space - 12) : Math.floor(space / 2)
  const right = getTextWidth(meta) + 10
  const label = pxTruncate('●   ' + view.title.toUpperCase(), width - right - 18)
  const textObject = [
    row(1, 'title', margin, top, width - right - 8, 32, label, { textColor:3 }),
    row(2, 'place', margin + width - right, top, right, 32, meta, { textColor:timer ? 4 : 3 }),
    row(3, 'body', margin, top + 32 + gap, width, bodyHeight, body, { isEventCapture:1 })
  ]
  if (showHint) {
    textObject.push(row(4, 'help', margin, top + 32 + gap * 2 + bodyHeight, width, 32, hint, { textColor:2 }))
  }
  // Empty, shallow text containers draw the track and its filled segment.
  const y = top + 32 + Math.floor(gap / 2) - 2
  textObject.push(row(5, 'track', margin, y + 1, width, 2, '', { paddingLength:0, borderWidth:1, borderColor:3 }))
  if (view.count > 1) {
    const length = Math.max(4, Math.round(width * (view.at + 1) / view.count))
    textObject.push(row(6, 'progress', margin, y, length, 4, '', { paddingLength:0, borderWidth:2, borderColor:15 }))
  }
  return { containerTotalNum:textObject.length, textObject }
}

export async function attach(act, message, exit, live) {
  const bridge = await Promise.race([
    waitForEvenAppBridge(),
    new Promise((_, reject) => setTimeout(() => reject(new Error('No glasses')), 4500))
  ])
  if (!live()) throw new Error('Closed')
  let active = true, ready = false, last = '', sent = '', chain = Promise.resolve()
  const queue = job => {
    // Even only accepts one native operation at a time. Coalesce queued frames.
    chain = chain.then(job).catch(() => {
      last = sent = ''
      message('G2 did not accept the update. Check your glasses in Even.')
    })
  }

  const off = bridge.onEvenHubEvent(event => {
    if (!live() || !active) return
    const item = event.sysEvent ?? event.textEvent ?? event.listEvent
    if (!item) return
    const kind = item.eventType ?? Gesture.CLICK_EVENT
    if ([Gesture.SYSTEM_EXIT_EVENT, Gesture.ABNORMAL_EXIT_EVENT].includes(kind)) return exit()
    if (kind === Gesture.FOREGROUND_ENTER_EVENT) { last = sent = ''; return }
    if (kind === Gesture.DOUBLE_CLICK_EVENT) return act('back')
    if (!ready || !sent || sent !== last) return
    if (kind === Gesture.SCROLL_TOP_EVENT) return act('previous')
    if (kind === Gesture.SCROLL_BOTTOM_EVENT) return act('next')
    if (kind === Gesture.CLICK_EVENT && (event.textEvent || event.listEvent || item.eventSource || item.eventType === Gesture.CLICK_EVENT)) {
      void act('tap')
    }
  })

  function draw(view) {
    const frame = JSON.stringify(view)
    if (frame === last) return
    last = frame
    queue(async () => {
      if (!active || !live() || last !== frame) return
      const page = layout(view)
      if (!ready) ready = await bridge.createStartUpPageContainer(new CreateStartUpPageContainer(page)) === 0
      else if (!await bridge.rebuildPageContainer(new RebuildPageContainer(page))) throw new Error('Rebuild failed')
      if (!ready) ready = await bridge.rebuildPageContainer(new RebuildPageContainer(page))
      if (!ready) throw new Error('G2 unavailable')
      sent = frame
      message('Connected to Even. Keep this view open while using G2.')
    })
  }
  return {
    draw,
    blank() { draw({ title:'ClawLens', kind:'offline', at:0, count:1, text:'Reconnecting…', tap:'Wait' }) },
    close() {
      active = false
      if (typeof off === 'function') off()
      queue(async () => { if (ready) await bridge.shutDownPageContainer(0) })
    }
  }
}
