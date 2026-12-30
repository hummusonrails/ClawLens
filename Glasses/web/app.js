import { ask, kept } from './ask.js'
import { latest, receive, shelf } from './books.js'
import * as hub from './hub.js'
import { news } from './news.js'
import * as phone from './phone.js'
import { address } from './address.js'
import { linking } from './server.js'
import { back, close, draw, menu, onDraw, push, time, top } from './stage.js'
import { load, state } from './store.js'
import { lists, remaining, ring, timer } from './tools.js'

function books() {
  const scene = shelf()
  push(scene)
  void receive(scene).then(phone.shelf)
}

const home = menu({
  title:'ClawLens', meta:() => time(Date.now()), footer:'Swipe   ·   Tap to open   ·   Double tap to exit',
  rows:() => [
    { name:'Ask', detail:'Speak to OpenClaw, or pick a saved question.', open:() => push(ask()) },
    { name:'Today', detail:'Your calendar and what’s due.', open:() => push(kept('today', 'Today')) },
    { name:'Mail', detail:'New mail that matters.', open:() => push(kept('mail', 'Mail')) },
    { name:'News', detail:'Headlines from your feeds.', open:() => push(news()) },
    { name:'Books', detail:latest(), open:books },
    { name:'Lists', detail:state.lists.map(list => list.title).join('\n') || 'Checklists and cue cards.', open:() => push(lists()) },
    { name:'Timer', detail:remaining() || 'Pick a length.', open:() => push(timer()) },
  ],
})

const hands = {
  tap:() => top().tap?.(),
  swipe:step => top().swipe?.(step),
  back() { if (!back()) void hub.leave() },
}

onDraw(frame => {
  phone.mirror(frame)
  hub.draw(frame, text => phone.status(text, 'g2'))
})

async function start() {
  const glasses = await hub.connect({
    ...hands, heard:pcm => top()?.heard?.(pcm), resume:draw,
    exit() { close(); phone.status('ClawLens is closed on G2. Open it again from the glasses menu.') },
  })
  try { await load() }
  catch { return phone.status('Your saved books and lists couldn’t be read, so nothing was changed. Close ClawLens and open it again.') }
  phone.start({ ...hands, show:draw, glasses })
  push(home)
  if (address && !state.linked) push(linking())
  let minute = 0
  setInterval(() => {
    ring()
    top().tick?.()
    const now = Math.floor(Date.now() / 60_000)
    if (now !== minute) { minute = now; if (top() === home) draw() }
  }, 1000)
}
void start()
