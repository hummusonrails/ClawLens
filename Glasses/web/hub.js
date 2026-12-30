// The only module that talks to Even. Everything else describes a frame.
import {
  CreateStartUpPageContainer, RebuildPageContainer, TextContainerProperty, ImageContainerProperty,
  TextContainerUpgrade, ImageRawDataUpdate, ImageRawDataUpdateResult, AudioInputSource,
  OsEventTypeList as Gesture, waitForEvenAppBridge
} from './even.js'
import { pxTruncate } from './pretext.js'
import { fit } from './pages.js'

const limit = 6000
let bridge = null, ready = false, stalled = false
let chain = Promise.resolve(), frames = Promise.resolve()
let drawn = null, revision = 0

// Even accepts one native call at a time. A timeout does not cancel the call,
// so the queue stays occupied until it settles.
function enqueue(job) {
  let expired = false
  const call = chain.then(() => {
    if (expired) throw new Error('Expired')
    return job()
  })
  chain = call.then(() => {}, () => {})
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => { expired = stalled = true; reject(new Error('Timed out')) }, limit)
    call.then(value => { stalled = false; resolve(value) }, reject).finally(() => clearTimeout(timer))
  })
}

function containers(frame) {
  const text = (id, name, x, y, w, h, content, style = {}) => new TextContainerProperty({
    containerID:id, containerName:name, xPosition:x, yPosition:y, width:w, height:h,
    isEventCapture:0, paddingLength:4, textColor:4, zOrderIndex:id, content, ...style
  })
  const textObject = [
    text(1, 'title', 0, 0, 398, 36, frame.title, { isEventCapture:frame.tiles ? 1 : 0 }),
    text(2, 'meta', 398, 0, 178, 36, frame.meta, { textColor:3 }),
    text(3, 'footer', 0, 258, 576, 30, frame.footer, { paddingLength:0, textColor:2 }),
  ]
  const imageObject = []
  if (frame.tiles) {
    for (let i = 0; i < 4; i++) {
      imageObject.push(new ImageContainerProperty({
        containerID:12 + i, containerName:'tile' + i, xPosition:(i % 2) * 288,
        yPosition:38 + Math.floor(i / 2) * 108, width:288, height:108, zOrderIndex:8 + i
      }))
    }
  } else if (frame.list) {
    const { labels, selected } = frame.list
    const first = Math.max(0, Math.min(selected - 2, labels.length - 4))
    labels.slice(first, first + 4).forEach((label, i) => {
      const active = first + i === selected
      textObject.push(text(4 + i, 'row' + i, 0, 44 + i * 52, 290, 47,
        pxTruncate((active ? '▶  ' : '     ') + label, 268), {
          paddingLength:7, borderWidth:active ? 2 : 0, borderColor:15, borderRadius:9,
          textColor:active ? 4 : 2, isEventCapture:active ? 1 : 0
        }))
    })
    textObject.push(text(8, 'body', 306, 46, 270, 200, frame.body, { textColor:3 }))
  } else {
    textObject.push(text(8, 'body', 0, 40, 576, 216, frame.body, {
      paddingLength:12, borderWidth:1, borderColor:8, borderRadius:8, isEventCapture:1
    }))
  }
  return { containerTotalNum:textObject.length + imageObject.length, textObject, imageObject }
}

const complete = frame => ({
  ...frame, title:pxTruncate(frame.title, 380), meta:pxTruncate(frame.meta || ' ', 168),
  body:(frame.list ? fit(frame.body ?? '', 258, 7) : frame.body) || ' ', footer:frame.footer || ' '
})
const shape = frame => JSON.stringify([!!frame.tiles, frame.list?.labels, frame.list?.selected])

async function paint(frame, id) {
  const page = containers(frame)
  const before = drawn
  // Until every part has landed, assume nothing about what G2 shows.
  drawn = null
  const reset = !ready || !before || shape(before) !== shape(frame)
  if (!ready) {
    // A page left open by an earlier launch refuses a second startup page.
    ready = await enqueue(() => bridge.createStartUpPageContainer(new CreateStartUpPageContainer(page))) === 0 ||
      await enqueue(() => bridge.rebuildPageContainer(new RebuildPageContainer(page)))
    if (!ready) throw new Error('No glasses')
  } else if (reset) {
    if (!await enqueue(() => bridge.rebuildPageContainer(new RebuildPageContainer(page)))) throw new Error('Refused')
  } else {
    for (const [containerID, containerName] of [[1, 'title'], [2, 'meta'], [3, 'footer'], [8, 'body']]) {
      if (before[containerName] === frame[containerName] || (containerID === 8 && frame.tiles)) continue
      const update = new TextContainerUpgrade({
        containerID, containerName, content:frame[containerName], contentOffset:0, contentLength:0
      })
      if (!await enqueue(() => bridge.textContainerUpgrade(update))) throw new Error('Refused')
    }
  }
  for (let i = 0; frame.tiles && i < 4; i++) {
    if (id !== revision) return
    if (!reset && before.tiles[i] === frame.tiles[i]) continue
    const imageData = Array.from(atob(frame.tiles[i]), c => c.charCodeAt(0))
    const image = new ImageRawDataUpdate({ containerID:12 + i, containerName:'tile' + i, imageData })
    if (!ImageRawDataUpdateResult.isSuccess(await enqueue(() => bridge.updateImageRawData(image)))) throw new Error('Refused')
  }
  drawn = frame
}

export function draw(frame, status) {
  if (!bridge) return
  const id = ++revision
  const next = complete(frame)
  frames = frames.then(async () => {
    if (id !== revision) return
    try {
      await paint(next, id)
      if (id === revision) status('')
    } catch {
      if (id === revision) status(stalled ? 'G2 stopped responding. Close ClawLens on the glasses and open it again.' :
        'Connect your G2 in Even, then tap Show on G2.')
    }
  })
}

export async function connect({ tap, swipe, back, heard, resume, exit }) {
  bridge = await Promise.race([
    waitForEvenAppBridge(),
    new Promise(resolve => setTimeout(() => resolve(null), 4500))
  ])
  if (!bridge) return false
  bridge.onEvenHubEvent(event => {
    if (event.audioEvent) return heard(event.audioEvent.audioPcm)
    const item = event.sysEvent ?? event.textEvent ?? event.listEvent
    if (!item) return
    const kind = item.eventType ?? Gesture.CLICK_EVENT
    if (kind === Gesture.FOREGROUND_ENTER_EVENT) { drawn = null; return resume() }
    if (!ready) return
    if (kind === Gesture.SYSTEM_EXIT_EVENT || kind === Gesture.ABNORMAL_EXIT_EVENT) {
      ready = false
      drawn = null
      return exit()
    }
    if (kind === Gesture.DOUBLE_CLICK_EVENT) return back()
    if (kind === Gesture.SCROLL_TOP_EVENT) return swipe(-1)
    if (kind === Gesture.SCROLL_BOTTOM_EVENT) return swipe(1)
    // An absent type means a click, but only from a real control.
    if (kind === Gesture.CLICK_EVENT &&
        (event.textEvent || event.listEvent || item.eventSource || item.eventType === Gesture.CLICK_EVENT)) tap()
  })
  return true
}

// Even asks the person to confirm. If they stay, this page is still in use, so
// nothing is torn down until the exit event arrives.
export const leave = () => bridge && enqueue(() => bridge.shutDownPageContainer(1)).catch(() => {})

export const microphone = on => bridge
  ? enqueue(() => bridge.audioControl(on, AudioInputSource.Glasses))
  : Promise.resolve(false)

// Even keeps this storage for the app until it is uninstalled. A plain
// browser preview uses its own storage.
export async function readSetting(name) {
  return bridge ? enqueue(() => bridge.getLocalStorage(name)) : localStorage.getItem(name)
}
export async function writeSetting(name, value) {
  if (!bridge) return localStorage.setItem(name, value)
  if (!await enqueue(() => bridge.setLocalStorage(name, value))) throw new Error('Not saved')
}
