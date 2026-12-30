#!/usr/bin/env node
// Puts ClawLens on your own G2, connected to your own OpenClaw.
//   node setup.mjs           set up, or update after pulling a new version
//   node setup.mjs book FILE send a book to Books on G2
//   node setup.mjs status    show what is running
//   node setup.mjs remove    take everything back out
import { spawnSync } from 'node:child_process'
import { createHash, randomBytes } from 'node:crypto'
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import { basename, dirname, join } from 'node:path'
import { createInterface } from 'node:readline/promises'
import { parseArgs } from 'node:util'
import { openLink } from './plugin/link.js'

const here = import.meta.dirname
const mount = '/clawlens-g2', sdk = '0.0.16', family = 'com.clawlens.u'
const portal = 'https://hub.evenrealities.com'
const wait = ms => new Promise(resolve => setTimeout(resolve, ms))

class Stop extends Error {}
const stop = text => { throw new Stop(text) }
const done = text => console.log('  ✓ ' + text)
const warn = text => console.log('  ! ' + text)

async function ask(question) {
  const lines = createInterface({ input:process.stdin, output:process.stdout })
  lines.on('SIGINT', () => process.kill(process.pid, 'SIGINT'))
  try { return (await lines.question(question)).trim() } finally { lines.close() }
}
const agreed = async question => /^(y(es)?)?$/i.test(await ask(question + ' [Y/n] '))

function run(command, args, { seconds = 120, show = false } = {}) {
  const { status, stdout, stderr, error } = spawnSync(command, args, {
    cwd:here, encoding:'utf8', timeout:seconds * 1000, maxBuffer:16_000_000,
    stdio:show ? 'inherit' : ['ignore', 'pipe', 'pipe'],
  })
  const text = [stderr, stdout].join('\n').trim()
  return { ok:status === 0, status, out:stdout ?? '', text, missing:error?.code === 'ENOENT' }
}
function json(text) {
  const at = text.search(/^[{[]/m)
  try { return at < 0 ? null : JSON.parse(text.slice(at)) } catch { return null }
}
const last = text => text.split('\n').filter(Boolean).slice(-6).join('\n')

// OpenClaw

const openclaw = (args, options) => run('openclaw', args, options)
const setting = path => {
  const got = openclaw(['config', 'get', path, '--json'])
  return got.ok ? JSON.parse(got.out.trim()) : undefined
}

function findOpenClaw() {
  const file = openclaw(['config', 'file'])
  if (file.missing) stop('OpenClaw isn’t installed on this computer. Run this where OpenClaw runs: https://docs.openclaw.ai')
  if (!file.ok) stop('OpenClaw couldn’t read its settings.\n' + last(file.text))
  if (setting('gateway.mode') === 'remote') stop('OpenClaw on this computer uses a gateway somewhere else. Run this on that computer.')
  const config = file.out.trim().split('\n').at(-1).replace(/^~(?=\/)/, homedir())
  const state = join(process.env.OPENCLAW_STATE_DIR || dirname(config), 'clawlens')
  const port = Number(process.env.OPENCLAW_GATEWAY_PORT) || setting('gateway.port') || 18789
  const secure = setting('gateway.tls.enabled') === true
  const gateway = openclaw(['gateway', 'status', '--require-rpc'], { seconds:40 })
  if (!gateway.ok) stop('OpenClaw’s gateway isn’t running. Start it with: openclaw gateway start')
  return { state, local:`${secure ? 'https+insecure' : 'http'}://127.0.0.1:${port}` }
}

// The plugin's own answer, since OpenClaw returns a web page for unknown paths.
async function answers(origin, seconds) {
  const until = Date.now() + seconds * 1000
  do {
    try {
      const reply = await fetch(origin + mount + '/hello', { signal:AbortSignal.timeout(20_000), redirect:'error' })
      if ((await reply.json()).app === 'clawlens') return true
    } catch {}
    await wait(Math.min(1000, Math.max(0, until - Date.now())))
  } while (Date.now() < until)
  return false
}

async function installPlugin({ local }) {
  const added = openclaw(['plugins', 'install', join(here, 'plugin'), '--force', '--accept-capabilities'], { seconds:180 })
  if (!added.ok) stop('OpenClaw didn’t accept the ClawLens plugin.\n' + last(added.text))
  if (local.startsWith('http:') && !await answers(local, 40)) {
    stop('The plugin is installed, but OpenClaw hasn’t loaded it. Run: openclaw gateway restart\nThen run this again.')
  }
  done('ClawLens plugin added to OpenClaw')
}

// A short tone is enough: a working speech service hears no words in it, and a
// broken one returns its own error.
function tone(file) {
  const rate = 16_000, count = rate * 1.5, wav = Buffer.alloc(44 + count * 2)
  wav.write('RIFF', 0); wav.writeUInt32LE(36 + count * 2, 4); wav.write('WAVEfmt ', 8); wav.writeUInt32LE(16, 16)
  wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22); wav.writeUInt32LE(rate, 24); wav.writeUInt32LE(rate * 2, 28)
  wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34); wav.write('data', 36); wav.writeUInt32LE(count * 2, 40)
  for (let i = 0; i < count; i++) wav.writeInt16LE(Math.round(3000 * Math.sin(i * 440 * 2 * Math.PI / rate)), 44 + i * 2)
  writeFileSync(file, wav)
}

function checkVoice() {
  const path = 'plugins.entries.clawlens.config.voice'
  const services = (json(openclaw(['infer', 'audio', 'providers', '--json']).out) ?? [])
    .filter(service => service.configured && service.defaultModels?.audio)
    .sort((a, b) => Number(!!b.selected) - Number(!!a.selected))
    .map(service => ({ first:!!service.selected, model:service.id + '/' + service.defaultModels.audio }))
  const chosen = setting(path)
  const folder = mkdtempSync(join(tmpdir(), 'clawlens-'))
  const hears = model => {
    const heard = openclaw(['infer', 'audio', 'transcribe', '--file', join(folder, 'tone.wav'), '--model', model, '--json'], { seconds:45 })
    return json(heard.out)?.ok === true || /empty output/i.test(heard.text)
  }
  try {
    tone(join(folder, 'tone.wav'))
    if (chosen && hears(chosen)) return done('Voice works, with ' + chosen)
    const found = services.find(service => service.model !== chosen && hears(service.model))
    if (!found) {
      return warn('No working speech service in OpenClaw, so Speak won’t work yet. Everything else will.\n' +
        '    Add one, then run this again: https://docs.openclaw.ai/nodes/audio')
    }
    // OpenClaw's own first choice needs no setting.
    if (found.first && chosen) openclaw(['config', 'unset', path])
    if (!found.first && !openclaw(['config', 'set', path, found.model]).ok) return warn('Voice works with ' + found.model + ', but OpenClaw didn’t save it.')
    done('Voice works, with ' + found.model)
  } finally { rmSync(folder, { recursive:true, force:true }) }
}

// Tailscale

const places = ['tailscale', '/Applications/Tailscale.app/Contents/MacOS/Tailscale']
let tailscale

function findTailscale() {
  tailscale = places.find(place => !run(place, ['version']).missing)
  if (!tailscale) stop('Tailscale connects your phone to this computer privately. Install it on both, sign in to the same account, then run this again: https://tailscale.com/download')
  const status = json(run(tailscale, ['status', '--json']).out)
  if (status?.BackendState !== 'Running') stop('Tailscale isn’t connected on this computer. Open it and sign in, then run this again.')
  if (!status.CertDomains?.length) stop('Turn on HTTPS certificates for your Tailscale network, then run this again: https://login.tailscale.com/admin/dns')
  const phones = Object.values(status.Peer ?? {}).filter(peer => /^(ios|android)$/i.test(peer.OS))
  if (!phones.length) warn('Your phone isn’t on this Tailscale network yet. Install Tailscale on it and sign in to the same account.')
  else if (!phones.some(phone => phone.Online)) warn('Tailscale looks off on your phone. Turn it on before you open ClawLens.')
  const host = status.Self.DNSName.replace(/\.$/, '')
  const serve = json(run(tailscale, ['serve', 'status', '--json']).out) ?? {}
  if (serve.AllowFunnel?.[host + ':443']) {
    stop('Tailscale Funnel makes this computer’s HTTPS address public, and ClawLens would be public with it.\n' +
      'Turn Funnel off for port 443, or give ClawLens another private address with --url.')
  }
  return { origin:'https://' + host, target:serve.Web?.[host + ':443']?.Handlers?.[mount]?.Proxy }
}

function share(found, target) {
  if (found.target === target) return false
  const shared = run(tailscale, ['serve', '--bg', '--set-path', mount, target], { seconds:40 })
  if (!shared.ok) stop('Tailscale couldn’t share ClawLens.\n' + last(shared.text))
  return true
}

function ownAddress(value) {
  let url
  try { url = new URL(value) } catch { stop('--url needs an address like https://claw.example.com') }
  if (url.protocol !== 'https:' || url.port || url.username || url.pathname !== '/' || url.search || url.hash) {
    stop('--url needs an https address with no port or path, like https://claw.example.com')
  }
  return url.origin
}

// Even

const cli = join(here, 'node_modules', '.bin', 'evenhub')
function even(...args) {
  const got = run(cli, [...args, '--json'], { seconds:180 })
  return { ...(json(got.out) ?? json(got.text) ?? { ok:false, message:last(got.text) || 'Even didn’t answer.' }), exit:got.status }
}
const refused = (what, got) => stop(what + '\n' + [got.message, got.hint].filter(Boolean).join('\n'))

function installTools() {
  const added = run('npm', ['ci', '--ignore-scripts', '--no-audit', '--no-fund'], { seconds:180 })
  if (added.missing) stop('npm isn’t installed. It comes with Node.js: https://nodejs.org')
  if (!added.ok) stop('Even’s tools couldn’t be downloaded.\n' + last(added.text))
}

async function account() {
  for (let tries = 0; tries < 4; tries++) {
    const me = even('self-check')
    if (me.ok && me.role) return me.email
    if (me.ok) {
      await ask(`\n  Sign in once at ${portal} with ${me.email}.\n  That lets the account add its own apps. Press Enter when you’re in. `)
      if (even('self-check').role) continue
    } else if (me.exit !== 2) refused('Even couldn’t check your account.', me)
    console.log('\n  Sign in to Even, with the account you use in the Even app on your phone.')
    const email = me.email ?? await ask('  Email: ')
    run(cli, ['login', '-e', email], { seconds:600, show:true })
  }
  stop('Even didn’t sign you in. Run this again to retry.')
}

function build(origin) {
  const root = join(here, '.build'), web = join(root, 'app'), pack = name => join(here, 'node_modules', '@evenrealities', name)
  rmSync(root, { recursive:true, force:true })
  mkdirSync(root, { recursive:true })
  cpSync(join(here, 'web'), web, { recursive:true })
  cpSync(join(pack('even_hub_sdk'), 'dist', 'index.js'), join(web, 'even.js'))
  cpSync(join(pack('pretext'), 'dist', 'font_measure.js'), join(web, 'pretext.js'))
  cpSync(join(pack('even_hub_sdk'), 'LICENSE'), join(web, 'NOTICE'))
  cpSync(join(here, '..', 'LICENSE'), join(web, 'LICENSE'))
  writeFileSync(join(web, 'address.js'), `export const address = ${JSON.stringify(origin)}\n`)
  const manifest = JSON.parse(readFileSync(join(here, 'app.json'), 'utf8'))
  manifest.permissions.find(permission => permission.name === 'network').whitelist = [origin]
  const hash = createHash('sha256').update(JSON.stringify(manifest))
  for (const name of readdirSync(web).sort()) hash.update(name).update(readFileSync(join(web, name)))
  return { root, web, manifest, hash:hash.digest('hex') }
}

const parts = version => version.split('.').map(Number)
const newest = versions => versions.map(item => item.version).sort((a, b) => {
  const [x, y] = [parts(a), parts(b)]
  return x[0] - y[0] || x[1] - y[1] || x[2] - y[2]
}).at(-1)
function listing(id) {
  const got = even('ls', id)
  if (got.ok) return got.versions
  return got.exit === 3 ? [] : refused('Even couldn’t list your apps.', got)
}

function publish(app, saved, save) {
  if (!saved.id) {
    // Someone moving to a new computer already has the app in their account.
    const mine = even('ls')
    if (!mine.ok) refused('Even couldn’t list your apps.', mine)
    saved.id = mine.apps.find(item => item.package_id.startsWith(family))?.package_id ?? family + randomBytes(5).toString('hex')
    save()
  }
  const before = listing(saved.id)
  const live = version => listing(saved.id).find(item => item.version === version)
  let version = saved.version
  if (saved.hash !== app.hash || !before.some(item => item.version === version)) {
    version = before.length ? newest(before).replace(/\d+$/, n => Number(n) + 1) : '1.0.0'
    const file = join(app.root, 'clawlens.ehpk'), manifest = join(app.root, 'app.json')
    writeFileSync(manifest, JSON.stringify({ ...app.manifest, package_id:saved.id, version }, null, 2))
    const packed = even('pack', manifest, app.web, '-o', file, '--sdk-ver', sdk)
    if (!packed.ok) refused('Even couldn’t pack the app.', packed)
    const sent = before.length
      ? even('upload', file, '--package-id', saved.id, '-m', 'Built from ClawLens source.')
      : even('create', file, '--package-id', saved.id, '--name', 'ClawLens', '--tagline', 'Your OpenClaw on G2',
        '--description', 'Ask your own OpenClaw, see today, mail and news, and read books on G2.', '--icon', join(here, 'icon.png'))
    // Even can finish the upload and still report a problem, so look before giving up.
    if (!sent.ok && !live(version)) refused('Even didn’t accept the upload.', sent)
    Object.assign(saved, { version, hash:app.hash })
    save()
  }
  if (!live(version)?.channels?.includes('beta')) {
    const moved = even('promote', version, '--package-id', saved.id, '--to', 'beta')
    if (!moved.ok && !live(version)?.channels?.includes('beta')) refused('Even didn’t move the app to beta.', moved)
    done(`ClawLens ${version} is in your Even account as a private beta`)
    return true
  }
  done(`ClawLens ${version} in your Even account is up to date`)
  return false
}

function tester(id, email) {
  const mine = () => even('testers', '--package-id', id).testers?.find(person => person.email.toLowerCase() === email.toLowerCase())?.status
  let status = mine()
  if (status === 'Active' || status === 'Invited') return status
  const added = even('testers', 'add', email, '--package-id', id, ...(status ? ['--reinvite'] : []))
  status = mine()
  if (!status) refused('Even didn’t invite you as a tester.', added)
  return status
}

// Glasses

async function link(glasses) {
  for (;;) {
    let request
    while (!(request = glasses.pending())) await wait(700)
    console.log(`\n  Your glasses show:  ${[...request.code].join(' ')}`)
    const reply = await ask('  Same characters? Press Enter to link them, or type n: ')
    if (/^(y(es)?)?$/i.test(reply)) {
      if (glasses.decide(request, true)) return
      console.log('  That code ran out. Your glasses will show a new one.')
    } else {
      glasses.decide(request, false)
      console.log('  Not linked. Waiting for your glasses…')
    }
  }
}

function memory(state) {
  const file = join(state, 'app.json')
  const saved = existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : {}
  return { saved, file, save() { mkdirSync(state, { recursive:true, mode:0o700 }); writeFileSync(file, JSON.stringify(saved, null, 2), { mode:0o600 }) } }
}

async function setUp(url) {
  if (!process.stdin.isTTY) stop('Run this in a terminal, since it asks a few questions.')
  if (url) ownAddress(url)
  console.log('ClawLens for Even G2\n\nChecking this computer…')
  const claw = findOpenClaw()
  const { saved, save } = memory(claw.state)
  if (url === undefined) url = saved.url
  const own = url && ownAddress(url), found = own ? { origin:own } : findTailscale()
  const { origin } = found, glasses = openLink(claw.state)
  if (found.target && found.target !== claw.local + mount && !saved.shared) {
    stop(`Tailscale already shares something else at ${origin}${mount}. Remove that, then run this again.`)
  }
  done('OpenClaw is running')
  if (!saved.agreed) {
    console.log(`
This will:
  • add the ClawLens plugin to OpenClaw on this computer
  • ${own ? `use ${origin}${mount}, which you already send to OpenClaw` : `share ${origin}${mount} with your own Tailscale devices, and nothing else`}
  • add ClawLens to your Even account as a private beta that only you can install

Even receives the app with the address above in it. It never gets a key to OpenClaw.
Glasses you link can ask your OpenClaw agent for anything you could ask it yourself.
`)
    if (!await agreed('Go ahead?')) stop('Nothing was changed.')
    saved.agreed = true
  }
  if (own) saved.url = own; else delete saved.url
  save()
  console.log()
  installTools()
  await installPlugin(claw)
  checkVoice()
  if (!own && share(found, claw.local + mount)) { saved.shared = true; save() }
  // The first visit can wait while Tailscale gets a certificate.
  if (!await answers(origin, 90)) {
    stop(own ? `${origin}${mount}/hello doesn’t reach OpenClaw. Send that path to ${claw.local}${mount} and run this again.`
      : `${origin} isn’t answering yet. Give Tailscale a minute, then run this again.`)
  }
  done(`Your phone can reach OpenClaw at ${origin}`)
  const email = await account()
  const updated = publish(build(origin), saved, save)
  const status = tester(saved.id, email)
  const linked = glasses.linked() && !glasses.pending()
  if (linked && !updated) return console.log('\nAll set. ClawLens is in the menu on your G2.')
  if (linked) return console.log('\nTo finish: in the Even app, open Me → Beta tester and update ClawLens.')
  const steps = [
    ...(status === 'Invited' ? [`Open the email Even sent to ${email} and accept the invitation.`] : []),
    'In the Even app, open Me → Beta tester and install ClawLens.',
    'Open ClawLens from the menu on your G2. It shows six characters.',
  ]
  console.log('\nOn your phone:\n' + steps.map((step, i) => `  ${i + 1}. ${step}`).join('\n'))
  console.log('\nWaiting for your glasses… (Ctrl+C stops. Run this again to pick up here.)')
  await link(glasses)
  console.log('\nLinked. On your G2, choose Ask and say something.')
}

function sendBook(path, page) {
  if (!path) stop('Name the book: node setup.mjs book ~/Downloads/book.epub')
  if (!/\.(epub|txt)$/i.test(path)) stop('Choose an EPUB without copy protection, or a plain text file.')
  if (page !== undefined && !/^[1-9]\d{0,5}$/.test(page)) stop('--page needs a page number, like --page 120')
  const file = statSync(path, { throwIfNoEntry:false })
  if (!file?.isFile()) stop('There is no file at ' + path)
  if (file.size > 64 * 1024 * 1024) stop('This book is over 64 MB, which is more than ClawLens can open.')
  const glasses = openLink(findOpenClaw().state)
  if (!glasses.linked()) stop('No glasses are linked yet. Run: node setup.mjs')
  glasses.send(basename(path), page ? Number(page) : null, readFileSync(path))
  done('Ready. Open Books on your G2 to read it' + (page ? ' from page ' + page : '') + '.')
}

async function show() {
  const claw = findOpenClaw(), { saved } = memory(claw.state)
  if (!saved.id) return console.log('ClawLens isn’t set up here yet. Run: node setup.mjs')
  const origin = saved.url ?? findTailscale().origin
  const line = (name, value) => console.log('  ' + name.padEnd(12) + value)
  line('Address', origin + (await answers(origin, 1) ? ', working' : ', not answering. Run setup.mjs again.'))
  line('Glasses', openLink(claw.state).linked() ? 'linked' : 'not linked')
  if (!existsSync(cli)) installTools()
  const beta = even('ls', saved.id).versions?.find(item => item.channels?.includes('beta'))?.version
  line('Even app', beta ? beta + ', private beta' : 'not found. Run setup.mjs again.')
}

async function remove() {
  if (!process.stdin.isTTY) stop('Run this in a terminal, since it asks first.')
  const claw = findOpenClaw(), { saved, file, save } = memory(claw.state)
  console.log(`This removes ClawLens from your Even account, OpenClaw${saved.shared ? ' and Tailscale' : ''}.`)
  console.log('Books and lists on your phone go when you delete ClawLens in the Even app.')
  if ((await ask('Type remove to continue: ')).toLowerCase() !== 'remove') stop('Nothing was changed.')
  if (saved.id) {
    if (!existsSync(cli)) installTools()
    await account()
    const gone = even('rm', '--app', saved.id, '--yes')
    if (!gone.ok && gone.exit !== 3) refused('Even didn’t delete the app, so nothing else was removed.', gone)
    delete saved.id
    save()
    done('Removed from your Even account')
  }
  if (saved.shared) {
    if (findTailscale().target) {
      const off = run(tailscale, ['serve', '--https=443', '--set-path', mount, 'off'])
      if (!off.ok) stop('Tailscale still shares ClawLens.\n' + last(off.text))
    }
    delete saved.shared
    save()
    done('Tailscale no longer shares it')
  }
  const out = openclaw(['plugins', 'uninstall', 'clawlens', '--force'])
  if (!out.ok && !/not found|not installed|unknown/i.test(out.text)) stop('OpenClaw still has the plugin.\n' + last(out.text))
  openLink(claw.state).forget()
  rmSync(file, { force:true })
  done('Removed from OpenClaw')
}

try {
  if (process.platform === 'win32') stop('On Windows, run this inside WSL, where OpenClaw runs.')
  const { values, positionals:[verb = 'setup', ...rest] } = parseArgs({
    allowPositionals:true, options:{ url:{ type:'string' }, page:{ type:'string' }, help:{ type:'boolean', short:'h' } },
  })
  const jobs = { setup:() => setUp(values.url), book:() => sendBook(rest[0], values.page), status:show, remove }
  if (values.help || rest.length > (verb === 'book') || !Object.hasOwn(jobs, verb)) {
    console.log('node setup.mjs           Set up ClawLens on G2, or update it\n' +
      'node setup.mjs book FILE Send an EPUB to Books on G2. Add --page 120 to open it there\n' +
      'node setup.mjs status    Show what is running\n' +
      'node setup.mjs remove    Take everything back out\n\n' +
      '--url https://claw.example.com    Use your own private HTTPS address instead of Tailscale')
  } else await jobs[verb]()
} catch (error) {
  console.error('\n' + (error instanceof Stop || error.code?.startsWith('ERR_PARSE') ? error.message : error.stack))
  process.exitCode = 1
}
