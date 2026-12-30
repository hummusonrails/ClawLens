// Lay out text with the phone's own fonts and send it as four images. Any
// script the phone can show is readable, whatever the glasses font includes.
import { BookError } from './epub.js'
import { getTextWidth } from './pretext.js'

const width = 576, height = 216, perPage = 6
const font = '500 24px system-ui, sans-serif'

// Letters in the font on the glasses. Text with anything else is drawn as images.
const builtIn = /^[\n\x20-\x7e\u00a0-\u017f\u2010-\u2022\u2026\u20ac]*$/

function wrap(text, room) {
  const lines = []
  for (const paragraph of text.split('\n')) {
    let line = ''
    for (let word of paragraph.split(' ')) {
      if (line && getTextWidth(line + ' ' + word) <= room) { line += ' ' + word; continue }
      if (line) lines.push(line)
      while (getTextWidth(word) > room) {
        let end = 1
        while (getTextWidth(word.slice(0, end + 1)) <= room) end++
        lines.push(word.slice(0, end))
        word = word.slice(end)
      }
      line = word
    }
    lines.push(line)
  }
  return lines
}

export function fit(text, room, count) {
  const lines = wrap(text, room)
  return lines.length <= count ? lines.join('\n') : lines.slice(0, count - 1).concat(lines[count - 1] + '…').join('\n')
}

// Any text as screens for the glasses, each either plain text or four images.
export async function sheets(text) {
  if (!builtIn.test(text)) {
    const layout = await typeset(text)
    return layout.starts.map((_, page) => ({ get tiles() { return tiles(layout, page) } }))
  }
  const lines = wrap(text.trim(), 536), screens = []
  while (lines.length) {
    while (lines[0] === '') lines.shift()
    screens.push({ body:lines.splice(0, 7).join('\n').trimEnd() })
  }
  return screens
}

function surface(w, h) {
  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  const ctx = canvas.getContext('2d', { alpha:false })
  ctx.fillRect(0, 0, w, h)
  return ctx
}

export async function typeset(text, active = () => true, headings = []) {
  const ctx = surface(width, height)
  ctx.font = font
  const lines = [], starts = [], chapters = []
  const fits = s => s.length <= 200 && ctx.measureText(s).width <= width - 16
  const letters = new Intl.Segmenter(undefined, { granularity:'grapheme' })
  let current = '', offset = 0, heading = 0, steps = 0, rested = performance.now()
  const flush = () => {
    if (!current) return
    const starting = heading < headings.length && headings[heading].offset <= offset
    // A chapter always begins at the top of a page.
    if (starting) while (lines.length % perPage) lines.push('')
    if (lines.length >= 160000) throw new BookError('This book is too long. Choose a shorter one.')
    if (lines.length % perPage === 0) starts.push(offset)
    while (heading < headings.length && headings[heading].offset <= offset) {
      const at = starts.length - 1
      if (chapters[chapters.length - 1]?.at !== at) chapters.push({ name:headings[heading].name, at })
      heading++
    }
    lines.push(current)
    current = ''
  }
  // Let swipes through during a long book.
  const rest = async () => {
    if (++steps % 128 || performance.now() - rested < 16) return
    await new Promise(resolve => setTimeout(resolve, 0))
    if (!active()) throw new BookError('Closed.')
    rested = performance.now()
  }
  for (const match of text.matchAll(/\S+|[\r\n]+/gu)) {
    const word = match[0]
    await rest()
    if (word[0] === '\n' || word[0] === '\r') { flush(); continue }
    if (current && (word.length > 100 || !fits(current + ' ' + word))) flush()
    let at = match.index
    if (!current) offset = at
    if (word.length <= 100 && fits(word)) { current += (current ? ' ' : '') + word; continue }
    for (const { segment } of letters.segment(word)) {
      await rest()
      if (segment.length > 128) throw new BookError('This text contains an unsupported character.')
      if (!fits(current + segment)) flush()
      if (!current) offset = at
      current += segment
      at += segment.length
    }
  }
  flush()
  if (!lines.length) throw new BookError('There is no readable text here.')
  return { lines, starts, chapters }
}

export function tiles({ lines }, page) {
  const ctx = surface(width, height)
  ctx.font = font
  ctx.fillStyle = 'white'
  lines.slice(page * perPage, (page + 1) * perPage).forEach((line, n) => {
    const rtl = /^[^\p{Letter}]*[\u0590-\u08ff]/u.test(line)
    ctx.direction = rtl ? 'rtl' : 'ltr'
    ctx.textAlign = 'start'
    ctx.fillText(line, rtl ? width - 8 : 8, 26 + 35 * n, width - 16)
  })
  const tile = surface(width / 2, height / 2)
  return [0, 1, 2, 3].map(i => {
    tile.drawImage(ctx.canvas, (i % 2) * width / 2, Math.floor(i / 2) * height / 2, width / 2, height / 2,
      0, 0, width / 2, height / 2)
    return tile.canvas.toDataURL('image/png').split(',')[1]
  })
}
