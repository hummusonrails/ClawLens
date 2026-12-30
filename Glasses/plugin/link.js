// One pair of glasses, approved once on this computer. The glasses keep a random
// key; only its hash is stored here. setup.mjs reads and answers the same files,
// so approving needs access to this computer's OpenClaw folder and nothing else.
import { createHash, randomInt, timingSafeEqual } from 'node:crypto'
import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

const letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'
const lifetime = 3 * 60_000
const same = (a, b) => !!a && a.length === b?.length && timingSafeEqual(Buffer.from(a), Buffer.from(b))

export function openLink(dir) {
  mkdirSync(dir, { recursive:true, mode:0o700 })
  const read = name => {
    try { return JSON.parse(readFileSync(join(dir, name), 'utf8')) }
    catch (error) { if (error.code === 'ENOENT') return null; throw error }
  }
  const write = (name, value) => {
    const draft = join(dir, name + '.new')
    writeFileSync(draft, JSON.stringify(value), { mode:0o600 })
    renameSync(draft, join(dir, name))
  }
  const pending = () => {
    const request = read('request.json')
    return request?.until > Date.now() ? request : null
  }
  return {
    pending,
    linked: () => read('linked.json'),
    owner(authorization) {
      const key = /^Bearer ([\w-]{43})$/.exec(authorization ?? '')?.[1]
      const hash = key && createHash('sha256').update(key).digest('hex')
      return { hash, linked:!!hash && same(read('linked.json')?.hash, hash) }
    },
    // A waiting request is never replaced, so nobody can swap in their own code.
    request(hash) {
      let request = pending()
      if (request && !same(request.hash, hash)) return null
      if (!request) {
        const code = Array.from({ length:6 }, () => letters[randomInt(letters.length)]).join('')
        request = { hash, code, until:Date.now() + lifetime }
        write('request.json', request)
      }
      return request
    },
    decide(request, approved) {
      const current = pending()
      if (!current || !same(current.hash, request.hash) || current.code !== request.code) return false
      if (approved) write('linked.json', { hash:current.hash, at:new Date().toISOString() })
      rmSync(join(dir, 'request.json'), { force:true })
      return true
    },
    forget() {
      for (const name of ['request.json', 'linked.json']) rmSync(join(dir, name), { force:true })
    },
  }
}
