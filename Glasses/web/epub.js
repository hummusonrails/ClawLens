// Read only the linear spine as inert text. Never insert the publisher's
// markup into the WebView or load links, styles, fonts or other assets.
export class BookError extends Error {}

const protectedBook = () => new BookError('This book needs a licensed reader. Choose a DRM-free EPUB from Kobo or eBooks.com.')
const invalid = () => new BookError('Choose an unprotected, text-based EPUB or a plain text file.')
const large = () => new BookError('This book is too large. Open a shorter section instead.')
const decoder = new TextDecoder('utf-8', {fatal:true})
const maxText = 3_000_000

const table = Uint32Array.from({length:256}, (_,i)=>{
  let value=i
  for (let bit=0;bit<8;bit++) value=(value>>>1)^((value&1) ? 0xedb88320 : 0)
  return value
})
function checkedText(bytes, crc) {
  let value=0xffffffff
  for (let i=0;i<bytes.length;i++) value=(value>>>8)^table[(value^bytes[i])&255]
  if (((value^0xffffffff)>>>0)!==crc) throw invalid()
  return decoder.decode(bytes)
}
const yieldToPhone = () => new Promise(resolve=>setTimeout(resolve,0))

async function archive(file, active) {
  if (file.size>64*1024*1024) throw large()
  const bytes = new Uint8Array(await file.arrayBuffer())
  const data = new DataView(bytes.buffer)
  const u16 = (i)=>data.getUint16(i,true), u32 = (i)=>data.getUint32(i,true)
  let end = bytes.length-22
  while (end>=Math.max(0,bytes.length-65557) && u32(end)!==0x06054b50) end--
  if (end<0 || u32(end)!==0x06054b50 || u16(end+4) || u16(end+6) ||
      u16(end+10)>6000 || u16(end+8)!==u16(end+10) || end+22+u16(end+20)!==bytes.length) throw invalid()
  const index = new Map()
  const start = u32(end+16)
  if (start+u32(end+12)!==end) throw invalid()
  let at = start
  for (let i=0;i<u16(end+10);i++) {
    if (at+46>end || u32(at)!==0x02014b50) throw invalid()
    const length = u16(at+28)
    if (!length || length>2048 || at+46+length>end || u16(at+34)!==0 || (u16(at+8)&0x2041)) throw invalid()
    const name = decoder.decode(bytes.subarray(at+46,at+46+length))
    if (index.has(name) || name.includes('\0') || name.startsWith('/') || name.includes('\\') ||
        name.split('/').some(part=>part==='..' || part==='.')) throw invalid()
    index.set(name,{offset:u32(at+42),size:u32(at+20),plain:u32(at+24),method:u16(at+10),flags:u16(at+8),crc:u32(at+16)})
    at += 46+length+u16(at+30)+u16(at+32)
  }
  if (at!==end) throw invalid()
  if (index.has('META-INF/rights.xml') || index.has('META-INF/license.lcpl')) throw protectedBook()
  // Apply both declared and actual expansion limits, including repeated references.
  let remaining = 12_000_000, compressed = 16_000_000
  const excluded = new Set()
  async function read(path) {
    if (!active()) throw invalid()
    if (excluded.has(path)) throw protectedBook()
    const entry = index.get(path)
    if (!entry) throw invalid()
    const {offset,size,plain,method,flags,crc} = entry
    if (plain>4_000_000 || size>4_100_000 || (remaining-=plain)<0 || (compressed-=size)<0) throw large()
    if (offset+30>start || u32(offset)!==0x04034b50 || u16(offset+8)!==method || u16(offset+6)!==flags) throw invalid()
    const begin = offset+30+u16(offset+26)+u16(offset+28)
    if (begin+size>start || u16(offset+26)>2048 ||
        decoder.decode(bytes.subarray(offset+30,offset+30+u16(offset+26)))!==path) throw invalid()
    if (!(flags&8) && (u32(offset+14)!==crc || u32(offset+18)!==size || u32(offset+22)!==plain)) throw invalid()
    const packed = bytes.subarray(begin,begin+size)
    if (method===0 && size===plain) return checkedText(packed,crc)
    if (method!==8) throw invalid()
    const output = new Uint8Array(plain)
    const reader = new Blob([packed]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader()
    let n = 0
    try {
      while (true) {
        if (!active()) throw invalid()
        const {done,value} = await reader.read()
        if (done) break
        if (n+value.length>plain) throw invalid()
        output.set(value,n)
        n+=value.length
      }
    } finally { await reader.cancel().catch(()=>{}) }
    if (n!==plain) throw invalid()
    return checkedText(output,crc)
  }
  // Some otherwise open editions declare protected embedded fonts. G2
  // uses the system font. Never open those resources or protected content.
  if (index.has('META-INF/encryption.xml')) {
    const doc=xml(await read('META-INF/encryption.xml'))
    const entries=doc.getElementsByTagNameNS('*','EncryptedData')
    if (!entries.length) throw protectedBook()
    for (const entry of entries) {
      const refs=entry.getElementsByTagNameNS('*','CipherReference')
      const uri=refs[0]?.getAttribute('URI')
      if (refs.length!==1 || !uri || !/\.(otf|ttf|woff2?)$/i.test(uri)) throw protectedBook()
      excluded.add(relative('',uri))
    }
  }
  return read
}

function xml(raw) {
  if (/<!ENTITY|<\?xml-stylesheet/i.test(raw)) throw invalid()
  // Some XML parsers still process XHTML style elements in a detached
  // document. Treat XHTML and SVG as ordinary XML, using local names below.
  const clean = raw.replace(/<!DOCTYPE[^>\[]*>/i,'').replace(/&nbsp;/g,' ')
    .replace(/(\sxmlns(?::[\w.-]+)?\s*=\s*["'])http:\/\/www\.w3\.org\/(1999\/xhtml|2000\/svg)(?=["'])/g,'$1urn:book:$2')
  if (/<!DOCTYPE/i.test(clean)) throw invalid()
  const doc = new DOMParser().parseFromString(clean,'application/xml')
  if (doc.getElementsByTagNameNS('*','parsererror').length) throw invalid()
  return doc
}

function relative(base, href) {
  const path = decodeURIComponent(href.split('#')[0])
  if (!path || /[:\\\0]/.test(path) || path.startsWith('/')) throw invalid()
  const parts = base.split('/').slice(0,-1)
  for (const part of path.split('/')) {
    if (part==='..') {
      if (!parts.pop()) throw invalid()
    } else if (part && part!=='.') parts.push(part)
  }
  return parts.join('/')
}

const label = (value) => (value || '').replace(/[\u202a-\u202e\u2066-\u2069]/g,'')
  .replace(/\s+/gu,' ').trim().slice(0,140)

function chapter(doc) {
  const body = doc.getElementsByTagNameNS('*','body')[0]
  if (!body) throw invalid()
  let text = ''
  const headings =[]
  function walk(node, depth) {
    if (depth>80) throw invalid()
    if (node.nodeType===Node.TEXT_NODE || node.nodeType===Node.CDATA_SECTION_NODE) {
      text+=node.textContent?.replace(/\s+/g,' ') || ''
      return
    }
    if (node.nodeType!==Node.ELEMENT_NODE) return
    const el = node
    if (/^(script|style|iframe|object|svg|template|noscript|audio|video)$/i.test(el.localName) ||
        el.hasAttribute('hidden') || el.getAttribute('aria-hidden')==='true') return
    const start=text.length
    for (const child of el.childNodes) walk(child,depth+1)
    if (/^h[12]$/i.test(el.localName)) {
      const name=label(text.slice(start))
      if (name) headings.push({name,offset:start})
    }
    if (/^(br|p|div|li|tr|section|h[1-6]|blockquote|pre)$/i.test(el.localName)) text+='\n'
  }
  walk(body,0)
  return {text,headings,heading:label(doc.getElementsByTagNameNS('*','title')[0]?.textContent)}
}

export async function openText(file, active) {
  if (/\.(acsm|lcpl)$/i.test(file.name)) throw protectedBook()
  if (/\.pdf$/i.test(file.name)) throw new BookError('Download the DRM-free EPUB version. PDF pages won’t fit on G2.')
  if (/\.txt$/i.test(file.name) || (file.type==='text/plain' && !/\.epub$/i.test(file.name))) {
    if (file.size>maxText) throw large()
    const text = decoder.decode(await file.arrayBuffer())
    if (text.includes('\0')) throw invalid()
    return text
  }
  const read = await archive(file,active)
  const container = xml(await read('META-INF/container.xml'))
  const path = relative('',container.getElementsByTagNameNS('*','rootfile')[0]?.getAttribute('full-path') || '')
  const opf = xml(await read(path))
  const metadata=opf.getElementsByTagNameNS('*','metadata')[0]
  const title=label(metadata?.getElementsByTagNameNS('*','title')[0]?.textContent) ||
    label(file.name.replace(/\.epub$/i,'')) || 'Untitled'
  const author=label(metadata?.getElementsByTagNameNS('*','creator')[0]?.textContent)
  const chapters =[]
  const items = new Map()
  const manifest=opf.getElementsByTagNameNS('*','item')
  if (manifest.length>6000) throw large()
  for (const el of manifest) {
    if (el.getAttribute('media-type')==='application/xhtml+xml') {
      const id=el.getAttribute('id')
      if (!id || items.has(id)) throw invalid()
      items.set(id,el.getAttribute('href') || '')
    }
  }
  let text = ''
  const spine=opf.getElementsByTagNameNS('*','itemref')
  if (spine.length>3000) throw large()
  let lastYield=performance.now()
  for (const el of spine) {
    if (performance.now()-lastYield>20) {
      await yieldToPhone()
      if (!active()) throw invalid()
      lastYield=performance.now()
    }
    if (el.getAttribute('linear')==='no') continue
    const href = items.get(el.getAttribute('idref') || '')
    if (!href) throw invalid()
    const raw=await read(relative(path,href))
    if (!active()) throw invalid()
    const section=chapter(xml(raw))
    if (!section.text.trim()) continue
    if (text) text+='\n'
    const start=text.length
    if (!section.headings.length) {
      chapters.push({name:section.heading || 'Section '+(chapters.length+1),offset:start})
    } else {
      for (const heading of section.headings) chapters.push({name:heading.name,offset:start+heading.offset})
    }
    if (chapters.length>6000) throw large()
    text+=section.text
    if (text.length>maxText) throw large()
  }
  if (!text.trim()) throw invalid()
  return {title,author,text,chapters}
}
