// Questions to OpenClaw: spoken, saved, and the two kept answers, Today and Mail.
import { microphone } from './hub.js'
import { clock, draw, menu, push, reader, replace, time, top } from './stage.js'
import { call, linking, Unlinked } from './server.js'
import { state } from './store.js'

const rate = 32_000, longest = 30
const retry = 'Tap to try again'
const wait = ms => new Promise(resolve => setTimeout(resolve, ms))

function wav(parts, length) {
  const file = new Uint8Array(44 + length), head = new DataView(file.buffer)
  const word = (at, text) => { for (let i = 0; i < 4; i++) file[at + i] = text.charCodeAt(i) }
  word(0, 'RIFF'); head.setUint32(4, 36 + length, true); word(8, 'WAVE'); word(12, 'fmt ')
  head.setUint32(16, 16, true); head.setUint16(20, 1, true); head.setUint16(22, 1, true)
  head.setUint32(24, 16_000, true); head.setUint32(28, rate, true); head.setUint16(32, 2, true); head.setUint16(34, 16, true)
  word(36, 'data'); head.setUint32(40, length, true)
  let at = 44
  for (const part of parts) { file.set(part, at); at += part.length }
  return file
}

// begin(again) starts a question. next is what a tap does after the answer; without
// it a tap asks again and the screen shows when the answer was made.
function answering({ title, begin, next, footer }) {
  let open = true, since = 0, words = '', finished = false, asked = false
  const page = reader({ title, footer, tap:() => finished && next ? next() : void run() })
  const say = text => { words = text; page.wait(text) }
  async function run() {
    since = Date.now()
    finished = false
    say('Sending…')
    try {
      let job = await begin(asked), misses = 0
      asked = true
      while (open && (job.state === 'listening' || job.state === 'thinking')) {
        say(job.state === 'listening' ? 'Reading your voice…' : (next ? job.question + '\n\n' : '') + 'Thinking…')
        // The answer waits on the computer, so a locked phone can come back for it.
        try { job = await call('/answer?id=' + job.id); misses = 0 }
        catch (error) {
          if (error instanceof Unlinked || ++misses > 5) throw error
          await wait(2000)
        }
      }
      since = 0
      finished = job.state === 'done'
      if (open) await page.show(job.answer, next && job.question || title, finished && !next ? time(job.at) : '', finished ? footer : retry)
    } catch (error) {
      since = 0
      if (!open) return
      if (error instanceof Unlinked) replace(linking(() => push(answering({ title, begin, next, footer }))))
      else await page.show(error.message, title, '', retry)
    }
  }
  page.enter = () => void run()
  page.close = () => { open = false }
  page.tick = () => { if (since) page.wait(words + '   ' + Math.round((Date.now() - since) / 1000) + ' s') }
  return page
}

export function speak() {
  const parts = []
  let length = 0, silence, ended = false, words = 'Starting the microphone…'
  const off = async () => {
    clearTimeout(silence)
    for (let i = 0; i < 2; i++) if (await microphone(false).catch(() => false)) return true
    return false
  }
  async function stop(reason) {
    if (ended) return
    ended = true
    words = reason
    if (!await off()) words = 'Can’t confirm that the microphone is off. Close ClawLens on G2.'
    if (top() === scene) draw()
    return words === reason
  }
  async function send() {
    if (!await stop('Sending…') || top() !== scene) return
    if (length < rate / 3) { words = 'That was too short.'; return draw() }
    const audio = wav(parts, length)
    replace(answering({
      title:'Ask', footer:'Tap to ask more', next:() => replace(speak()),
      begin:() => call('/ask', { post:true, audio }),
    }))
  }
  const scene = {
    async enter() {
      if (!await microphone(true).catch(() => false)) {
        return void stop('The microphone didn’t start. Allow it for ClawLens in the Even app.')
      }
      if (!ended && !length) silence = setTimeout(() => stop('No sound from G2. Check ClawLens’s microphone permission in Even.'), 6000)
    },
    heard(pcm) {
      if (ended || !pcm?.length) return
      clearTimeout(silence)
      const first = !length
      parts.push(pcm.slice())
      length += pcm.length
      if (length >= longest * rate) return void send()
      if (first) draw()
    },
    view:() => ended ? { title:'Ask', body:words, footer:'Tap to try again   ·   Double tap back' } : {
      title:'Ask', meta:length ? clock(Math.floor(length / rate)) : '', body:length ? 'Listening…' : words,
      footer:length ? 'Tap to send   ·   Double tap to cancel' : 'Double tap to cancel',
    },
    tick() { if (!ended && length) draw() },
    tap() {
      if (ended) return replace(speak())
      if (length) void send()
    },
    close() {
      if (ended) return
      ended = true
      void off()
    },
  }
  return scene
}

export const ask = () => menu({
  title:'Ask',
  rows:() => [
    { name:'Speak', detail:'Ask OpenClaw anything. Tap when you’re done talking.', open:() => push(speak()) },
    ...state.questions.map(question => ({
      name:question, detail:question,
      open:() => push(answering({
        title:question, footer:'Tap to speak', next:() => replace(speak()),
        begin:() => call('/ask', { post:true, json:{ question } }),
      })),
    })),
  ],
})

// Opens with the last answer at once. Tap asks again; a new day asks by itself.
export const kept = (name, title) => answering({
  title, footer:'Tap to refresh',
  async begin(again) {
    const { ready } = again ? {} : await call('/' + name)
    if (ready && new Date(ready.at).toDateString() === new Date().toDateString()) return { ...ready, state:'done' }
    return call('/' + name, { post:true })
  },
})
