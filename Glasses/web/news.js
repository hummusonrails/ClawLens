// Headlines from the feeds OpenClaw reads, and the text each feed includes.
import { back, menu, note, push, reader, replace, top } from './stage.js'
import { call, trouble } from './server.js'

function ago(at) {
  const hours = Math.floor((Date.now() - at) / 3_600_000)
  return !at ? '' : hours < 1 ? 'Now' : hours < 24 ? hours + ' h ago' : Math.floor(hours / 24) + ' d ago'
}

const story = ({ title, text, source, at }) => {
  const page = reader({ title:source || 'News', meta:ago(at) })
  page.enter = () => void page.show(title + '\n\n' + (text || 'This feed only shares the headline.'))
  return page
}

export function news() {
  const loading = note({ title:'News', body:'Getting the headlines…', tap() {} })
  loading.enter = async () => {
    try {
      const { stories } = await call('/news')
      if (top() !== loading) return
      replace(menu({
        title:'News',
        rows:() => stories.map(item => ({
          name:item.title, detail:item.title + '\n' + [item.source, ago(item.at)].filter(Boolean).join('  ·  '),
          open:() => push(story(item)),
        })),
      }))
    } catch (error) {
      if (top() !== loading) return
      back()
      trouble(error, 'News', () => push(news()))
    }
  }
  return loading
}
