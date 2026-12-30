// The page inside the Even app: what G2 shows, and everything easier to do with
// a keyboard.
import { add, read, remove } from './books.js'
import { BookError } from './epub.js'
import { host, unlink } from './server.js'
import { draw } from './stage.js'
import { save, state } from './store.js'

const el = id => document.getElementById(id)
const make = (tag, text, more) => Object.assign(document.createElement(tag), text === undefined ? {} : { textContent:text }, more)
const problems = { page:'', g2:'' }
const places = new Map()
let connected = false

export function status(text, from = 'page') {
  problems[from] = text
  el('status').textContent = problems.g2 || problems.page
  el('show').hidden = !connected || !problems.g2
}

const place = book => [book.author, 'Page ' + (book.at + 1) + ' of ' + book.count].filter(Boolean).join(' · ')

export function mirror({ title, meta, body, footer, list, tiles }) {
  // Page numbers and the link change from G2.
  for (const [book, small] of places) small.textContent = place(book)
  link()
  el('title').textContent = title
  el('meta').textContent = meta ?? ''
  el('footer').textContent = footer ?? ''
  el('rows').hidden = !list
  el('body').hidden = !!tiles
  el('paper').hidden = !tiles
  el('body').textContent = body ?? ''
  if (list) {
    const first = Math.max(0, Math.min(list.selected - 2, list.labels.length - 4))
    el('rows').replaceChildren(...list.labels.slice(first, first + 4).map((label, i) => {
      const row = make('li', label)
      if (first + i === list.selected) row.setAttribute('aria-current', 'true')
      return row
    }))
  }
  if (tiles) {
    const ctx = el('paper').getContext('2d')
    tiles.forEach((data, i) => {
      const image = new Image()
      image.onload = () => ctx.drawImage(image, (i % 2) * 288, Math.floor(i / 2) * 108)
      image.src = 'data:image/png;base64,' + data
    })
  }
}

async function keep() {
  try { await save(); status('') }
  catch { status('That change couldn’t be saved. Try again.') }
  draw()
  shelf()
}

export function shelf() {
  places.clear()
  el('books').replaceChildren(...state.books.map(book => {
    const row = make('li'), text = make('div')
    places.set(book, make('small', place(book)))
    text.append(make('strong', book.title), places.get(book))
    const drop = make('button', 'Remove', { type:'button' })
    drop.setAttribute('aria-label', 'Remove ' + book.title)
    drop.onclick = async () => {
      if (drop.textContent === 'Remove') { drop.textContent = 'Tap again'; return void setTimeout(() => { drop.textContent = 'Remove' }, 4000) }
      try { await remove(book); shelf() } catch { status('That book couldn’t be removed. Try again.') }
    }
    row.append(text, drop)
    return row
  }))
}

const cards = (text, before = []) => text.split('\n').map(line => line.trim()).filter(Boolean)
  .map(line => before.find(card => card.text === line) ?? { text:line })

function lists() {
  el('lists').replaceChildren(...state.lists.map(list => {
    const box = make('div', undefined, { className:'list' })
    const title = make('input', undefined, { type:'text', value:list.title, maxLength:60 })
    title.setAttribute('aria-label', 'Name')
    title.onchange = () => { list.title = title.value.trim() || 'Untitled'; void keep() }
    const text = make('textarea', undefined, { rows:Math.max(3, list.cards.length), value:list.cards.map(card => card.text).join('\n') })
    text.setAttribute('aria-label', list.title + ', one on each line')
    text.onchange = () => { list.cards = cards(text.value, list.cards); void keep() }
    const line = make('div', undefined)
    const drop = make('button', 'Remove', { type:'button', className:'plain' })
    drop.onclick = () => {
      if (drop.textContent === 'Remove') { drop.textContent = 'Tap again'; return void setTimeout(() => { drop.textContent = 'Remove' }, 4000) }
      state.lists = state.lists.filter(other => other !== list)
      void keep()
      lists()
    }
    line.append(make('span', list.kind === 'checklist' ? 'Checklist, one item on each line' : 'Cue cards, one on each line'), drop)
    box.append(title, text, line)
    return box
  }))
}

function link() {
  el('server').textContent = !host ? 'Not connected. Run setup on the computer with OpenClaw.' :
    state.linked ? 'Linked to ' + host : 'Not linked yet. Open Ask on G2 for the code.'
  el('unlink').hidden = !state.linked
}

export function start({ tap, swipe, back, show, glasses }) {
  connected = glasses
  if (!glasses) status('Open ClawLens in the Even app to use it on G2.')
  el('tap').onclick = tap
  el('back').onclick = back
  el('up').onclick = () => swipe(-1)
  el('down').onclick = () => swipe(1)
  el('show').onclick = show
  el('questions').value = state.questions.join('\n')
  el('questions').onchange = () => { state.questions = cards(el('questions').value).map(card => card.text); void keep() }
  const create = kind => () => {
    state.lists.push({ id:crypto.randomUUID(), kind, title:kind === 'checklist' ? 'New checklist' : 'New cue cards', cards:[] })
    lists()
    el('lists').lastElementChild.querySelector('input').select()
  }
  el('newChecklist').onclick = create('checklist')
  el('newCues').onclick = create('cues')
  el('file').onchange = async () => {
    const [file] = el('file').files
    if (!file) return
    el('file').disabled = true
    el('adding').textContent = 'Preparing ' + file.name + '…'
    try {
      const book = await add(file)
      el('adding').textContent = 'Added.'
      void read(book)
    } catch (error) {
      el('adding').textContent = error instanceof BookError ? error.message : 'This file couldn’t be opened. Choose an EPUB without copy protection.'
    }
    el('file').value = ''
    el('file').disabled = false
    shelf()
  }
  el('unlink').onclick = async () => {
    if (el('unlink').textContent !== 'Tap again to unlink') {
      el('unlink').textContent = 'Tap again to unlink'
      return void setTimeout(() => { el('unlink').textContent = 'Unlink these glasses' }, 4000)
    }
    try { await unlink() } catch (error) { status(error.message) }
    link()
  }
  shelf()
  lists()
  link()
}
