// The shelf and the page being read. Books are laid out once, on the phone.
import { BookError, openText } from './epub.js'
import { tiles, typeset } from './pages.js'
import { call } from './server.js'
import { back, draw, menu, note, push, top } from './stage.js'
import { dropBook, identify, loadBook, paces, save, state, storeBook } from './store.js'

const place = book => 'Page ' + (book.at + 1) + ' of ' + book.count

export async function add(file, active = () => true, page = 0) {
  const found = await openText(file, active)
  const { title, author, text, chapters } = typeof found === 'string'
    ? { title:file.name.replace(/\.txt$/i, ''), author:'', text:found, chapters:[] } : found
  const id = await identify(text), layout = await typeset(text, active, chapters)
  const before = state.books.find(book => book.id === id)
  // Follow the same passage, even if the phone's font has changed since.
  let at = 0
  if (page) at = Math.min(page, layout.starts.length) - 1
  else while (before && layout.starts[at + 1] <= before.offset) at++
  try { await storeBook(id, layout) }
  catch { throw new BookError('This iPhone has no room for the book. Free some space and add it again.') }
  const book = { id, title, author, at, offset:layout.starts[at], count:layout.starts.length }
  state.books = [book, ...state.books.filter(other => other.id !== id)]
  await save()
  return book
}

// Picks up a book sent from the computer, once, when Books opens. Books stays
// usable without a connection, so an unreachable computer isn't mentioned.
export async function receive(shelf) {
  if (!state.linked) return
  const sent = await call('/book').catch(() => ({}))
  if (!sent.id || sent.id === state.sent || top() !== shelf) return
  const name = sent.name.replace(/\.\w+$/, '')
  const waiting = note({ title:'Books', body:'Getting ' + name + ' from your computer…', tap() {} })
  const active = () => top() === waiting
  push(waiting)
  let book, problem
  try {
    const file = await call('/book/file?id=' + sent.id, { file:true })
    if (active()) book = await add(new File([file], sent.name), active, sent.page)
  } catch (error) { problem = error }
  if (!active()) return
  // A book that can't be read is not offered again. A lost connection is.
  if (book || problem instanceof BookError) {
    state.sent = sent.id
    await save().catch(() => {})
    if (!active()) return
  }
  back()
  if (book) await read(book)
  else push(note({ title:name, body:problem instanceof BookError ? problem.message : problem.message + '\n\nOpen Books again to retry.' }))
}

export async function remove(book) {
  await dropBook(book.id)
  state.books = state.books.filter(other => other !== book)
  await save()
  draw()
}

function reading(book, layout) {
  let auto = false, due = 0, warning = '', image = null, imaged = -1
  const last = () => book.at === layout.starts.length - 1
  function go(at) {
    book.at = Math.max(0, Math.min(at, layout.starts.length - 1))
    book.offset = layout.starts[book.at]
    due = Date.now() + state.pace * 1000
    if (last()) auto = false
    save().then(() => { warning = '' }, () => { warning = 'Place not saved' })
    if (top() === page) draw()
  }
  function toggle() {
    if (last()) return go(0)
    auto = !auto
    due = Date.now() + state.pace * 1000
    draw()
  }
  function options() {
    const choose = scene => { back(); push(scene) }
    const rows = [last()
      ? { name:'Read again', detail:'Go back to the start.', open() { back(); go(0) } }
      : { name:'Auto', detail:'Turn the page every ' + state.pace + ' seconds. Tap to pause.', open() { back(); toggle() } }]
    if (layout.chapters.length) rows.push({
      name:'Chapters', detail:'Jump to a chapter.',
      open() {
        const now = layout.chapters.findLastIndex(chapter => chapter.at <= book.at)
        choose(menu({
          title:'Chapters', at:Math.max(0, now),
          rows:() => layout.chapters.map(({ name, at }) => ({
            name, detail:name + '\n\nPage ' + (at + 1), open() { back(); go(at) },
          })),
        }))
      },
    })
    rows.push({
      name:'Speed', detail:'Now ' + state.pace + ' seconds a page.',
      open:() => choose(menu({
        title:'Speed', at:paces.indexOf(state.pace),
        rows:() => paces.map(pace => ({
          name:pace + ' seconds', detail:'Time on each page when reading by itself.',
          open() { state.pace = pace; back(); go(book.at) },
        })),
      })),
    })
    push(menu({ title:book.title, rows:() => rows }))
  }
  const page = {
    enter() {
      state.books = [book, ...state.books.filter(other => other !== book)]
      go(book.at)
    },
    view() {
      if (imaged !== book.at) { image = tiles(layout, book.at); imaged = book.at }
      return {
        title:book.title, meta:(book.at + 1) + ' / ' + layout.starts.length, tiles:image,
        footer:warning ? warning + '. Note your page number.' : auto ? 'Auto   ·   Tap to pause   ·   Double tap back' :
          (last() ? 'The end' : 'Swipe to read') + '   ·   Tap for options   ·   Double tap back',
      }
    },
    swipe(step) { auto = false; go(book.at + step) },
    tap() { if (auto) toggle(); else options() },
    tick() { if (auto && Date.now() >= due) go(book.at + 1) },
  }
  return page
}

export async function read(book) {
  const opening = note({ title:book.title, body:'Opening…', tap() {} })
  push(opening)
  const layout = await loadBook(book.id).catch(() => undefined)
  if (top() !== opening) return
  back()
  if (layout) push(reading(book, layout))
  else push(note({ title:book.title, body:'Add this EPUB again in ClawLens on your phone. Your place is saved: page ' + (book.at + 1) + '.' }))
}

export const latest = () => state.books[0] ? state.books[0].title + '\n\n' + place(state.books[0]) : 'Read EPUB books on G2.'

const empty = {
  name:'Add a book', detail:'Open ClawLens in the Even app on your phone and add an EPUB.',
  open:() => push(note({ title:'Books', body:'On your phone, open ClawLens in the Even app and tap Add a book.\n\nChoose an EPUB without copy protection, from Kobo, eBooks.com or Project Gutenberg.' })),
}
export const shelf = () => menu({
  title:'Books',
  rows:() => state.books.length ? state.books.map(book => ({
    name:book.title, detail:[book.title, book.author, '', place(book)].filter((line, i) => line || i === 2).join('\n'),
    open:() => void read(book),
  })) : [empty],
})
