const $ = id => document.getElementById(id)
const audience = location.pathname.endsWith('/slides/')
const clock = seconds => [Math.floor(seconds / 60), seconds % 60].map(n => String(n).padStart(2, '0')).join(':')
const show = (id, visible) => { $(id).hidden = !visible }
const say = message => { $('status').textContent = message }

let token = '', view = null, device = null
let polling = false, busy = false, generation = 0
let refresh, lastContact = 0

if (audience) {
  $('role').textContent = 'Audience'
  $('start').querySelector('h1').textContent = 'Ready for the first slide?'
  $('hint').textContent = 'Enter the audience code from ClawLens. This screen shows only the title of the current slide.'
  $('code-label').textContent = 'Audience code'
  show('controls', false)
  show('home', false)
}

async function request(path, data, credential) {
  const controller = new AbortController()
  const timeout = setTimeout(() => controller.abort(), 6000)
  try {
    const headers = { Accept: 'application/json' }
    if (data) headers['Content-Type'] = 'application/json'
    if (credential) headers.Authorization = 'Bearer ' + credential
    const result = await fetch('./' + path, {
      method: data ? 'POST' : 'GET', headers, body: data ? JSON.stringify(data) : undefined,
      signal: controller.signal, cache: 'no-store', credentials: 'omit', redirect: 'error', mode: 'same-origin'
    })
    if (!result.ok) throw new Error(String(result.status))
    return await result.json()
  } finally { clearTimeout(timeout) }
}

function leave(message = '') {
  generation++
  clearInterval(refresh)
  token = ''
  view = null
  busy = polling = false
  if (device) device.close()
  device = null
  for (const id of ['tool', 'body', 'count', 'time', 'device']) $(id).textContent = ''
  $('code').value = ''
  $('link').disabled = false
  show('session', false)
  show('start', true)
  document.body.classList.remove('live')
  say(message)
}

function draw(next) {
  if (view && next.revision < view.revision) return
  lastContact = Date.now()
  say('')
  if (audience) {
    $('body').textContent = next.title || 'Standing by'
    return
  }
  view = next
  $('tool').textContent = next.title
  $('count').textContent = (next.at + 1) + ' / ' + next.count
  $('body').textContent = (next.done ? '✓  ' : '') + next.text
  const timed = next.kind === 'timer' || next.seconds > 0 || next.tap === 'Restart'
  $('time').textContent = timed ? clock(next.seconds) + (next.running ? ' · Running' : next.seconds ? ' · Ready' : ' · Complete') : ''
  $('tap').textContent = next.tap
  show('timer', next.kind === 'timer')
  device?.draw(next)
}

function lost(error) {
  if (error.message === '401' || error.message === '403') {
    leave('This display has closed. Request a new code on the iPhone to reconnect.')
  } else if (Date.now() - lastContact > 10000) {
    leave('Connection lost. Request a new code on the iPhone.')
  } else {
    say('Checking the connection. Controls will return when the display is up to date.')
    view = null
    $('body').textContent = 'Reconnecting…'
    $('tool').textContent = $('count').textContent = $('time').textContent = ''
    device?.blank()
  }
}

async function poll() {
  if (!token || polling || busy) return
  const current = generation
  polling = true
  try {
    const value = await request('state', null, token)
    if (current === generation && !busy) draw(value)
  } catch (error) {
    if (current === generation && !busy) lost(error)
  } finally {
    if (current === generation) polling = false
  }
}

async function act(action) {
  if (audience || !view || busy || !token) return
  if (action === 'back') {
    if (view.kind === 'menu') return leave()
    action = 'home'
  }
  const current = generation
  busy = true
  try {
    const { selection, revision } = view
    const next = await request('control', { selection, revision, action }, token)
    if (current === generation) draw(next)
  } catch (error) {
    // Never replay a control after a timeout, disconnect or stale revision.
    if (current === generation && error.message !== '409') lost(error)
  } finally {
    if (current === generation) { busy = false; void poll() }
  }
}

async function glasses(current) {
  const message = text => { if (current === generation) $('device').textContent = text }
  message('Browser display active. Looking for G2…')
  try {
    const { attach } = await import('./device.js')
    if (current !== generation) return
    const surface = await attach(act, message, () => leave(), () => current === generation)
    if (current !== generation) return surface.close()
    device = surface
    if (view) device.draw(view)
  } catch {
    message('Browser display active. For G2, use an SDK-enabled bridge and open its QR in Even.')
  }
}

$('pair').addEventListener('submit', async event => {
  event.preventDefault()
  const code = $('code').value.toUpperCase().replace(/[\s-]/g, '')
  if (!/^[A-F0-9]{10}$/.test(code)) return say('Enter all 10 characters of your code.')
  if ($('link').disabled) return
  const current = ++generation
  $('link').disabled = true
  $('code').value = ''
  say('Connecting…')
  try {
    const result = await request('link', { code })
    if (current !== generation) return
    token = result.token
    show('start', false)
    show('session', true)
    document.body.classList.toggle('live', audience)
    say('')
    lastContact = Date.now()
    if (!audience) void glasses(current)
    refresh = setInterval(poll, audience ? 400 : 800)
    void poll()
  } catch {
    if (current === generation) leave('Couldn’t connect. Check the network and code or request a new code on the iPhone.')
  }
})

for (const id of ['previous', 'next', 'tap', 'home', 'extend', 'finish']) {
  $(id).addEventListener('click', () => act(id))
}
$('leave').addEventListener('click', () => leave())
window.addEventListener('pagehide', () => leave())
document.addEventListener('visibilitychange', () => { if (!document.hidden) void poll() })
document.addEventListener('keydown', event => {
  if (event.isComposing || event.metaKey || event.altKey || event.ctrlKey || event.repeat || !view) return
  const action = { ArrowLeft:'previous', ArrowUp:'previous', ArrowRight:'next', ArrowDown:'next', Escape:'back' }[event.key]
  if (action) { event.preventDefault(); void act(action) }
  if (event.target === document.body && [' ', 'Enter'].includes(event.key)) { event.preventDefault(); void act('tap') }
})
