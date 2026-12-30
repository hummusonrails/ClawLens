// Checklists, cue cards and the timer. None of them need a connection.
import { back, clock, draw, menu, note, push, reader, top } from './stage.js'
import { save, state } from './store.js'

const keep = () => save().catch(() => {})

const checklist = list => menu({
  title:list.title,
  meta:() => list.cards.filter(card => card.done).length + ' / ' + list.cards.length,
  footer:'Swipe   ·   Tap to check   ·   Double tap back',
  rows:() => [
    ...list.cards.map(card => ({
      name:(card.done ? '■  ' : '□  ') + card.text, detail:card.text,
      open() { card.done = !card.done; void keep(); draw() },
    })),
    { name:'Start over', detail:'Clear every check.', open() { for (const card of list.cards) card.done = false; void keep(); draw() } },
  ],
})

function cues(list) {
  let at = 0
  const go = to => {
    at = Math.max(0, Math.min(to, list.cards.length - 1))
    void page.show(list.cards[at].text)
  }
  const page = reader({ title:list.title })
  page.enter = () => go(0)
  page.swipe = step => go(at + step)
  page.tap = () => go(at + 1)
  const { view } = page
  page.view = () => ({
    ...view(), meta:(at + 1) + ' / ' + list.cards.length,
    footer:(at === list.cards.length - 1 ? 'Last card' : 'Tap for next') + '   ·   Double tap back',
  })
  return page
}

export const lists = () => menu({
  title:'Lists',
  rows:() => state.lists.filter(list => list.cards.length).map(list => ({
    name:list.title,
    detail:list.cards.map(card => (list.kind === 'checklist' ? card.done ? '■  ' : '□  ' : '') + card.text).join('\n'),
    open:() => push(list.kind === 'checklist' ? checklist(list) : cues(list)),
  })).concat(state.lists.some(list => list.cards.length) ? [] : [{
    name:'Add a list', detail:'Open ClawLens in the Even app on your phone.', open() {},
  }]),
})

// One timer. It keeps going while you use something else.
let ends = 0, held = 0, minutes = 0
const left = () => Math.max(0, held || Math.ceil((ends - Date.now()) / 1000))
export const remaining = () => ends || held ? clock(left()) + (held ? ' paused' : ' left') : ''
export function ring() {
  if (!ends || held || left()) return
  ends = 0
  if (top() === running) back()
  push(note({ title:'Timer', body:minutes + (minutes === 1 ? ' minute is up.' : ' minutes are up.'), footer:'Tap or double tap to close' }))
}
const running = {
  view:() => ({ title:'Timer', meta:minutes + ' min', body:'\n\n' + clock(left()) + (held ? '   Paused' : ''),
    footer:(held ? 'Tap to continue' : 'Tap to pause') + '   ·   Double tap back' }),
  tick() { if (!held) draw() },
  tap() {
    if (held) { ends = Date.now() + held * 1000; held = 0 }
    else held = left()
    draw()
  },
}
export const timer = () => menu({
  title:'Timer',
  rows:() => [
    ...(ends || held ? [{ name:'Now: ' + remaining(), detail:'Open the timer.', open:() => push(running) },
      { name:'Stop it', detail:'Clear the timer.', open() { ends = held = 0; draw() } }] : []),
    ...[1, 3, 5, 10, 15, 25, 45, 60].map(length => ({
      name:length + ' min', detail:'It keeps going while you use other parts of ClawLens.',
      open() { minutes = length; held = 0; ends = Date.now() + length * 60_000; push(running) },
    })),
  ],
})
