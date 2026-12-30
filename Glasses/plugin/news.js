// Headlines and whatever text each feed includes. No model is involved.
const defaults = [
  'https://feeds.bbci.co.uk/news/world/rss.xml',
  'https://feeds.npr.org/1001/rss.xml',
  'https://www.theverge.com/rss/index.xml',
]
const fresh = 15 * 60_000, largest = 4_000_000, perFeed = 8
const named = {
  amp:'&', lt:'<', gt:'>', quot:'"', apos:"'", nbsp:' ', hellip:'…', mdash:'\u2014', ndash:'\u2013',
  rsquo:'’', lsquo:'‘', ldquo:'“', rdquo:'”',
}

const decode = text => text.replace(/&(?:#(\d+)|#x([\da-f]+)|(\w+));/gi, (all, dec, hex, name) => {
  const code = dec ? Number(dec) : hex ? parseInt(hex, 16) : 0
  if (code) return code <= 0x10ffff ? String.fromCodePoint(code) : ''
  return named[name] ?? all
})
function field(item, ...names) {
  for (const name of names) {
    const found = new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)</${name}>`, 'i').exec(item)
    if (found) {
      return found[1].replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, (_, raw) => raw.replace(/&/g, '&amp;').replace(/</g, '&lt;'))
    }
  }
  return ''
}
// A feed escapes its HTML once for XML, so decode, drop the tags, decode again.
const plain = value => decode(decode(value)
  .replace(/<(script|style|figure)[\s\S]*?<\/\1>/gi, ' ')
  .replace(/<\/(p|div|li|h\d|blockquote)>|<br\s*\/?>/gi, '\n')
  .replace(/<[^>]+>/g, ' '))
  .replace(/[^\S\n]+/g, ' ').replace(/ ?\n\s*/g, '\n').trim()

export function parse(xml) {
  const items = xml.match(/<(item|entry)[\s>][\s\S]*?<\/\1>/gi) ?? []
  const source = plain(field(xml.slice(0, xml.search(/<(item|entry)[\s>]/i)), 'title')).slice(0, 40)
  return items.slice(0, perFeed).flatMap(item => {
    const title = plain(field(item, 'title')).replace(/\n/g, ' ').slice(0, 300)
    const text = plain(field(item, 'content:encoded', 'content') || field(item, 'description', 'summary')).slice(0, 20_000)
    const at = Date.parse(plain(field(item, 'pubDate', 'published', 'updated', 'dc:date'))) || 0
    return title ? [{ title, text:text === title ? '' : text, source, at }] : []
  })
}

async function read(url) {
  const answer = await fetch(url, { signal:AbortSignal.timeout(8000), headers:{ 'User-Agent':'ClawLens' } })
  if (!answer.ok) throw new Error('Feed returned ' + answer.status)
  const parts = []
  let size = 0
  for await (const part of answer.body) {
    if ((size += part.length) > largest) throw new Error('Feed is too large')
    parts.push(part)
  }
  return parse(Buffer.concat(parts).toString('utf8'))
}

export function newsstand(log) {
  let stories = [], at = 0, loading = null
  return async feeds => {
    if (stories.length && Date.now() - at < fresh) return { stories, at }
    loading ??= (async () => {
      const chosen = feeds?.length ? feeds : defaults
      const results = await Promise.allSettled(chosen.map(read))
      results.forEach((result, i) => {
        if (result.status === 'rejected') log.warn(`News: ${chosen[i]}: ${result.reason.message}`)
      })
      const lists = results.flatMap(result => result.status === 'fulfilled' ? [result.value] : [])
      // One from each source in turn, so a busy feed doesn't fill the list.
      const mixed = []
      for (let i = 0; i < perFeed; i++) for (const list of lists) if (list[i]) mixed.push(list[i])
      if (mixed.length) { stories = mixed.slice(0, 24); at = Date.now() }
    })().finally(() => { loading = null })
    await loading
    if (!stories.length) throw new Error('None of the news feeds answered.')
    return { stories, at }
  }
}
