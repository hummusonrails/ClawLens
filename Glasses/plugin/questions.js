// One question at a time to the person's own agent. The answer waits here, in
// memory only, so a phone that locks or loses signal can still collect it.
import { randomUUID } from 'node:crypto'
import { mkdtemp, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const patience = 3 * 60_000, idle = 30 * 60_000, kept = 12
const style = 'The person is wearing Even G2 smart glasses and reads your reply on a tiny plain text display. ' +
  'Reply in short plain sentences, or one item per line. No Markdown, HTML, tables or emoji, and no links unless asked. ' +
  'Give the answer first. This is the only reply they will see, so finish the work before you answer.'
export const defaults = {
  today:'What is on my calendar today? List what is still ahead, one event per line with its time. ' +
    'Then add anything due today that I should not miss. Only read, change nothing.',
  mail:'Which new or unread emails matter to me right now? One per line: who it is from and what they need. ' +
    'Only read. Do not send, reply, delete, archive or mark anything.',
}
export const sessionOf = /^agent:[^:]+:clawlens:/

class Told extends Error {}
const tidy = text => text.replace(/\*\*(.+?)\*\*/g, '$1').replace(/^#{1,6} +/gm, '').replace(/`+/g, '')
  .replace(/\[([^\]]+)\]\(https?:[^)]+\)/g, '$1').trim()
const show = ({ id, state, question, answer, at }) => ({ id, state, question, answer, at })
const over = job => job.state === 'done' || job.state === 'failed'

export function questions(api) {
  const jobs = new Map(), ready = {}
  let running = null, talk = { id:'', at:0 }

  function agentFor(cfg) {
    const list = cfg.agents?.list ?? []
    return api.pluginConfig?.agent || (list.find(agent => agent.default) ?? list[0])?.id || 'main'
  }

  async function hear(audio, cfg) {
    const [provider, ...model] = (api.pluginConfig?.voice ?? '').split('/')
    if (model.length) {
      const chosen = { provider, model:model.join('/'), capabilities:['audio'] }
      cfg = { ...cfg, tools:{ ...cfg.tools, media:{ ...cfg.tools?.media, models:[chosen] } } }
    }
    const dir = await mkdtemp(join(tmpdir(), 'clawlens-'))
    try {
      const filePath = join(dir, 'question.wav')
      await writeFile(filePath, audio, { mode:0o600 })
      const heard = await api.runtime.mediaUnderstanding.transcribeAudioFile({ filePath, cfg, mime:'audio/wav' })
      return heard?.text?.trim() ?? ''
    } catch (error) {
      api.logger.warn('Speech: ' + error.message)
      throw new Told('OpenClaw could not turn your voice into text. Saved questions still work.')
    } finally {
      await rm(dir, { recursive:true, force:true })
    }
  }

  async function run(job, audio) {
    const cfg = api.runtime.config.current()
    if (audio) {
      job.question = await hear(audio, cfg)
      if (!job.question) throw new Told('I did not catch that. Tap to try again.')
    }
    job.stop.signal.throwIfAborted()
    job.state = 'thinking'
    const agentId = agentFor(cfg)
    // Follow-up questions share a conversation until it has been quiet for a while.
    if (Date.now() - talk.at > idle) talk = { id:randomUUID(), at:0 }
    talk.at = Date.now()
    const result = await api.runtime.agent.runEmbeddedAgent({
      agentId, config:cfg, sessionId:talk.id, sessionKey:`agent:${agentId}:clawlens:${talk.id}`,
      runId:job.id, workspaceDir:api.runtime.agent.resolveAgentWorkspaceDir(cfg, agentId),
      prompt:job.question, extraSystemPrompt:style, timeoutMs:patience, abortSignal:job.stop.signal,
      disableMessageTool:true, terminalReplyExpectation:'required',
    })
    talk.at = Date.now()
    const parts = (result.payloads ?? []).filter(part => part.text && !part.isReasoning && !part.isError)
    job.answer = tidy(parts.map(part => part.text).join('\n'))
    if (!job.answer) {
      const reason = result.meta?.error
      api.logger.warn('Question: no answer' + (reason ? ': ' + (reason.message ?? reason.kind) : ''))
      throw new Told('OpenClaw finished without an answer. Tap to try again.')
    }
  }

  function ask({ question = '', audio, keep }) {
    // A new question replaces one nobody is waiting for any more.
    running?.stop.abort()
    const job = { id:randomUUID(), state:audio ? 'listening' : 'thinking', question, answer:'', at:0, stop:new AbortController() }
    running = job
    jobs.set(job.id, job)
    for (const id of [...jobs.keys()].slice(0, -kept)) jobs.delete(id)
    job.done = run(job, audio).then(() => { job.state = 'done' }, error => {
      job.state = 'failed'
      if (job.stop.signal.aborted) job.answer = 'Replaced by a newer question.'
      else if (error instanceof Told) job.answer = error.message
      else {
        api.logger.warn('Question: ' + error.message)
        job.answer = 'OpenClaw could not answer. Its log on your computer has the reason.'
      }
    }).then(() => {
      job.at = Date.now()
      if (keep && job.state === 'done') ready[keep] = { answer:job.answer, at:job.at }
      if (running === job) running = null
    })
    return show(job)
  }

  return {
    ask,
    prepared: name => ready[name] ?? null,
    prepare: name => ask({ question:api.pluginConfig?.[name] || defaults[name], keep:name }),
    // Holds briefly until something changes, so the phone needn't ask every second.
    async answer(id) {
      const job = jobs.get(id)
      if (!job) return null
      const before = job.state, until = Date.now() + 15_000
      while (job.state === before && !over(job) && Date.now() < until) {
        await Promise.race([job.done, new Promise(resolve => setTimeout(resolve, 400))])
      }
      return show(job)
    },
    forget() {
      running?.stop.abort()
      jobs.clear()
      for (const name in ready) delete ready[name]
      talk = { id:'', at:0 }
    },
  }
}
