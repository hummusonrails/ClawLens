// Bookmarks, lists and settings live in Even's app storage. Laid out books are
// larger and live in this app's database on the phone. If iOS clears a book,
// its bookmark remains and adding the same file restores it.
import { readSetting, writeSetting } from './hub.js'

const slot = 'clawlens.v1'
export const paces = [6, 9, 12, 15, 20, 30]
export let state = {
  books:[], pace:12, token:'', linked:false, sent:'',
  lists:[
    { id:'pitch', kind:'cues', title:'Quick pitch', cards:[
      { text:'Start with the problem. Who feels it?' }, { text:'Show the one thing that changes.' }, { text:'Ask for the next step.' }] },
    { id:'leave', kind:'checklist', title:'Before I leave', cards:[{ text:'Keys' }, { text:'Wallet' }, { text:'Phone charger' }] },
  ],
  questions:['What should I do next?', 'What is the weather today?', 'What is on my calendar tomorrow?'],
}

let writable = false, pending = Promise.resolve()

export async function load() {
  // An unreadable copy is never replaced with the examples above.
  const raw = await readSetting(slot)
  if (raw) state = { ...state, ...JSON.parse(raw) }
  writable = true
}

export function save() {
  if (!writable) return Promise.reject(new Error('Not loaded'))
  const snapshot = JSON.stringify(state)
  const write = pending.then(() => writeSetting(slot, snapshot))
  pending = write.catch(() => {})
  return write
}

function database(mode, job) {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open('clawlens-books', 1)
    open.onupgradeneeded = () => open.result.createObjectStore('pages')
    open.onerror = () => reject(open.error)
    open.onsuccess = () => {
      const db = open.result
      const tx = db.transaction('pages', mode)
      const request = job(tx.objectStore('pages'))
      tx.oncomplete = () => resolve(request.result)
      tx.onabort = () => reject(tx.error)
      db.close()
    }
  })
}
export const loadBook = id => database('readonly', store => store.get(id))
export const storeBook = (id, layout) => database('readwrite', store => store.put(layout, id))
export const dropBook = id => database('readwrite', store => store.delete(id))

export async function identify(text) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(bytes), b => b.toString(16).padStart(2, '0')).join('')
}
