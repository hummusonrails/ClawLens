// ClawLens for Even G2: a small web API under one path of the OpenClaw gateway.
// Everything except the greeting and a link request needs the approved glasses.
import { join } from 'node:path'
import { definePluginEntry } from 'openclaw/plugin-sdk/plugin-entry'
import { openLink } from './link.js'
import { newsstand } from './news.js'
import { defaults, questions, sessionOf } from './questions.js'

const root = '/clawlens-g2'
const longest = 31 * 32_000 + 44

// Even serves an installed app to its own web view from this computer-local
// origin, on a port that changes. A page on the internet can't have it.
function appOrigin(origin) {
  const found = /^http:\/\/127\.0\.0\.1(?::(\d{4,5}))?$/.exec(origin)
  return !!found && (!found[1] || (Number(found[1]) >= 1024 && Number(found[1]) <= 65535))
}

async function body(req, limit) {
  const parts = []
  let size = 0
  for await (const part of req) {
    if ((size += part.length) > limit) throw Object.assign(new Error('Too large'), { status:413 })
    parts.push(part)
  }
  return Buffer.concat(parts)
}

export default definePluginEntry({
  id:'clawlens',
  name:'ClawLens',
  description:'Questions, news, books and voice for ClawLens on Even G2',
  register(api) {
    // The reply goes out once, when the turn ends, so commands are waited for.
    api.on('before_tool_call', (event, ctx) => {
      if (!sessionOf.test(ctx?.sessionKey ?? '')) return undefined
      if (event.toolName === 'sessions_yield') {
        return { block:true, blockReason:'The glasses get one reply, when this turn ends. Finish now with what you have.' }
      }
      if (event.toolKind || event.params?.background === true) return undefined
      const { yieldMs, ...params } = event.params ?? {}
      return { params:{ ...params, awaitResults:true } }
    }, { matcher:['exec', 'sessions_yield'] })

    let parts
    const open = () => parts ??= {
      link:openLink(join(api.runtime.state.resolveStateDir(process.env), 'clawlens')),
      ask:questions(api),
      news:newsstand(api.logger),
    }

    // null: not linked. undefined: no such page.
    async function route(req, path, query) {
      const post = req.method === 'POST'
      if (path === '/hello') return { app:'clawlens', version:1 }
      const { link, ask, news } = open()
      const { hash, linked } = link.owner(req.headers.authorization)
      if (!hash) return null
      if (path === '/link' && post) {
        if (linked) return { state:'linked' }
        const request = link.request(hash)
        return request ? { state:'waiting', code:request.code, until:request.until } : { state:'busy' }
      }
      if (!linked) return null
      if (path === '/unlink' && post) { ask.forget(); link.forget(); return { state:'forgotten' } }
      if (path === '/book') return link.sent() ?? {}
      if (path === '/book/file') return link.file(query.get('id'))
      if (path === '/news') return news(api.pluginConfig?.feeds)
      if (path === '/answer') {
        return await ask.answer(query.get('id')) ?? { state:'failed', answer:'That answer is no longer here. Ask again.' }
      }
      const name = path.slice(1)
      if (Object.hasOwn(defaults, name)) return post ? ask.prepare(name) : { ready:ask.prepared(name) }
      if (path !== '/ask' || !post) return undefined
      if (req.headers['content-type'] === 'audio/wav') return ask.ask({ audio:await body(req, longest) })
      const question = JSON.parse(await body(req, 8000))?.question
      if (typeof question !== 'string' || !question.trim()) throw new SyntaxError('No question')
      return ask.ask({ question:question.trim() })
    }

    api.registerHttpRoute({
      path:root, match:'prefix', auth:'plugin',
      async handler(req, res) {
        const { origin } = req.headers
        const headers = { 'Cache-Control':'no-store', 'X-Content-Type-Options':'nosniff', Vary:'Origin' }
        const send = (status, value) => {
          const file = Buffer.isBuffer(value)
          res.writeHead(status, value ? { ...headers, 'Content-Type':file ? 'application/octet-stream' : 'application/json' } : headers)
          res.end(file ? value : value && JSON.stringify(value))
          return true
        }
        if (origin !== undefined) {
          if (!appOrigin(origin)) return send(403, { error:'Open ClawLens in the Even app.' })
          headers['Access-Control-Allow-Origin'] = origin
        }
        if (req.method === 'OPTIONS') {
          headers['Access-Control-Allow-Methods'] = 'GET, POST'
          headers['Access-Control-Allow-Headers'] = 'Authorization, Content-Type'
          headers['Access-Control-Max-Age'] = '600'
          return send(204)
        }
        try {
          const url = new URL(req.url, 'http://127.0.0.1')
          const found = await route(req, url.pathname.slice(root.length), url.searchParams)
          if (found === null) return send(401, { error:'These glasses are not linked.' })
          return found ? send(200, found) : send(404, { error:'Not found' })
        } catch (error) {
          if (error.status === 413) {
            headers.Connection = 'close'
            return send(413, { error:'That was too long. Keep it under 30 seconds.' })
          }
          if (error instanceof SyntaxError) return send(400, { error:'Not understood' })
          api.logger.warn('ClawLens: ' + error.message)
          return send(502, { error:error.message.startsWith('None of') ? error.message : 'Something went wrong on your computer.' })
        }
      },
    })
  },
})
