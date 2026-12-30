// Node 22+, no inbound ports. Only authenticated users in the server allowlist can consume searches.
import { readFileSync } from 'node:fs'
import { connect } from 'node:http2'
import { sign } from 'node:crypto'
import { pathToFileURL } from 'node:url'
import { setTimeout as sleep } from 'node:timers/promises'

const clean = value => String(value ?? '').replace(/\s+/g,' ').trim()
export function digest(data) {
  if (!Array.isArray(data?.results)) throw new Error('Invalid search response')
  const seen = new Set(), rows = []
  for (const result of data.results) {
    let url
    try { url = new URL(result.url) } catch { continue }
    if (url.protocol !== 'https:' || url.username || url.password || url.href.length > 700 || seen.has(url.href)) continue
    seen.add(url.href)
    const title = clean(result.title).slice(0,160) || url.hostname
    rows.push([title, clean(result.content).slice(0,480), url.href].filter(Boolean).join('\n'))
    if (rows.length === 5) break
  }
  return rows.join('\n\n') || 'Новых материалов не найдено.'
}
export async function cycle({rpc, search, push, owners, limit}) {
  const item = await rpc('omni_take_v5', {owners, daily_cap:limit})
  if (!item) return false
  let body = null, failure = null
  try { body = digest(await search(item.topic)) }
  catch { failure = 'Поиск недоступен. Проверьте подключение и лимит сервера, затем повторите.' }
  const done = await rpc('omni_finish_v5', { job:item.job, claim:item.claim, body, failure })
  if (done?.device && (failure || body !== item.previous)) await push(done.device)
  return true
}
function apnsSender(env) {
  if (!env.APNS_KEY_FILE) return async () => {}
  const key = readFileSync(env.APNS_KEY_FILE)
  const { APNS_KEY_ID:kid, APNS_TEAM_ID:iss, APNS_BUNDLE_ID:topic } = env
  if (!kid || !iss || !topic) throw new Error('Incomplete APNs settings')
  const endpoint = env.APNS_SANDBOX === '1' ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com'
  const encode = x => Buffer.from(JSON.stringify(x)).toString('base64url')
  let token, time = 0
  return async device => {
    if (!/^[a-f0-9]{32,512}$/.test(device)) return
    const iat = Math.floor(Date.now()/1000)
    if (!token || iat-time > 2700) {
      const header = encode({alg:'ES256',kid}) + '.' + encode({iss,iat})
      const signature = sign('sha256',Buffer.from(header),{key,dsaEncoding:'ieee-p1363'})
      token = header + '.' + signature.toString('base64url')
      time = iat
    }
    await new Promise((resolve,reject) => {
      const session = connect(endpoint)
      const stop = err => { clearTimeout(timer); session.destroy(); err ? reject(err) : resolve() }
      const timer = setTimeout(()=>stop(new Error('APNs timeout')),12000)
      session.on('error',stop)
      const req = session.request({':method':'POST',':path':'/3/device/'+device,
        'authorization':'bearer '+token,'apns-topic':topic,'apns-push-type':'alert','apns-expiration':'0'})
      req.on('error',stop)
      req.on('response',headers=>stop(headers[':status']===200 ? null : new Error('APNs refused')))
      req.end(JSON.stringify({aps:{alert:{title:'OmniMind',body:'В центре активности есть обновление.'},sound:'default'},omni:true}))
    })
  }
}
async function post(url, headers, body) {
  const response = await fetch(url,{method:'POST', redirect:'error',signal:AbortSignal.timeout(25000),
    headers:{'content-type':'application/json',...headers}, body:JSON.stringify(body)})
  if (!response.ok) throw new Error('HTTP '+response.status)
  const text = await response.text()
  return text.trim() ? JSON.parse(text) : null
}
export function configure(env) {
  const {SUPABASE_URL:url, SUPABASE_SERVICE_ROLE_KEY:key, TAVILY_API_KEY:tavily} = env
  const owners = (env.OMNI_OWNERS||'').split(',').map(s=>s.trim())
  const limit = Number(env.OMNI_DAILY_LIMIT || 5)
  if (!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(url) || !key || !tavily ||
      !owners.every(s=>/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s)) ||
      !Number.isInteger(limit) || limit < 1 || limit > 1000) throw new Error('Check server environment')
  const headers = {apikey:key}
  if (!key.startsWith('sb_secret_')) headers.authorization = 'Bearer '+key
  return {owners,limit,push:apnsSender(env),
    rpc:(fn,args)=>post(url+'/rest/v1/rpc/'+fn,headers,args),
    search:query=>post('https://api.tavily.com/search',{authorization:'Bearer '+tavily},{
      query,max_results:5,search_depth:'basic',time_range:'week',include_raw_content:false
    })
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const config = configure(process.env)
  for (;;) {
    let wait = 30000
    try { if (await cycle(config)) wait = 1000 }
    catch {
      console.error('Worker transport failure. Check Supabase and APNs settings.')
      if (process.argv.includes('--once')) process.exitCode = 1
    }
    if (process.argv.includes('--once')) break
    await sleep(wait)
  }
}
