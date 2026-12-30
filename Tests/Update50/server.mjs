import { strict as assert } from 'node:assert'
import { readFile } from 'node:fs/promises'
import { cycle, digest, configure } from '../../Server/worker.mjs'
assert.throws(()=>configure({}))
assert.equal(digest({results:[{url:'javascript:abc'}]}),'Новых материалов не найдено.')
assert.equal(digest({results:[{url:'https://test.com',title:'abc',content:'foo'},{url:'https://test.com'}]}),'abc\nfoo\nhttps://test.com/')
const log=[]
const rpc = async (fn,data)=> {
  log.push([fn,data])
  if(fn==='omni_take_v5') return {job:1,claim:2,topic:'DESI'}
  return {device:'test'}
}
await cycle({rpc,search:async q=>({results:[{url:'https://test.com',title:q}]}), push:d=>log.push(d)})
assert.equal(log[1][1].body,'DESI\nhttps://test.com/')
assert.equal(log[2],'test')
await cycle({rpc,search:async()=>{throw new Error('test')},push:()=>{}})
assert(log[4][1].failure)
await cycle({rpc:async(fn,d)=>fn==='omni_take_v5'?{job:2,claim:3,topic:'DESI',previous:digest({results:[]})}:{device:'d'},
  search:async()=>({results:[]}),push:()=>assert.fail()})
await cycle({rpc:async(fn,d)=>fn==='omni_finish_v5'?null:rpc(fn,d),search:async()=>({results:[]}),push:()=>assert.fail()})
console.log('Worker mocked searches, failed search, cancellation and notifications passed')
if (!process.env.PGLITE_PATH) process.exit(0)
const {PGlite} = await import(process.env.PGLITE_PATH)
const db = new PGlite()
const a='00000000-0000-0000-0000-000000000001', b='00000000-0000-0000-0000-000000000002'
await db.exec("create role anon; create role authenticated; create role service_role; create schema auth; create table auth.users(id uuid primary key); create function auth.uid() returns uuid language sql as $$select current_setting('my.uid')::uuid$$; insert into auth.users values ('"+a+"'),('"+b+"')")
const sql=await readFile(new URL('../../supabase-update-5.sql',import.meta.url),'utf8')
await db.exec(sql); await db.exec(sql)
async function get(query) { return Object.values((await db.query('select '+query)).rows[0])[0] }
const asUser=uid=>db.exec("reset role; set role authenticated; set my.uid='"+uid+"'")
await asUser(a)
assert.equal((await get("omni_sync_v5(0,'[1]')")).written,true)
assert.equal((await get("omni_sync_v5(0,'[2]')")).written,false)
assert.deepEqual((await get("omni_sync_v5()")).items,[1])
const create="omni_jobs_v5('create',gen_random_uuid(),'Test',extract(epoch from now())::float8-1,1)"
const job=(await get(create)).jobs[0].id
await asUser(b)
assert.deepEqual((await get("omni_sync_v5()")).items,[])
assert.deepEqual((await get("omni_jobs_v5('delete','"+job+"')")).jobs,[])
const take="omni_take_v5(array['"+a+"']::uuid[],2)"
await assert.rejects(get(take))
await assert.rejects(get('* from public.omni_watch_v5'))
await db.exec('reset role; set role service_role')
const first=await get(take)
assert.equal(first.job,job)
assert.equal(await get(take),null)
await asUser(a)
await get("omni_jobs_v5('stop')")
await db.exec('reset role; set role service_role')
const finish=j=>"omni_finish_v5('"+job+"','"+j.claim+"','done',null)"
assert.equal(await get(finish(first)),null)
assert.equal(await get(take),null)
await asUser(a)
await get("omni_jobs_v5('start')")
await db.exec('reset role; set role service_role')
const second=await get(take)
assert.notEqual(first.claim,second.claim)
assert.equal((await get(finish(second))).device,null)
assert.equal(await get(finish(second)),null)
await asUser(a)
const row=(await get("omni_jobs_v5()")).jobs[0]
assert(row.due>row.ran && row.report==='done' && row.state==='waiting' && row.changed===row.ran)
await db.exec("reset role; update public.omni_watch_v5 set due=extract(epoch from now())-1; set role service_role")
const renewed=await get("omni_take_v5(array['"+a+"']::uuid[],3)")
assert.equal(renewed.previous,'done')
await get(finish(renewed))
await asUser(a)
const same=(await get("omni_jobs_v5()")).jobs[0]
assert(same.changed===row.changed && same.ran>row.ran)
await get(create)
await db.exec('reset role; set role service_role')
assert.equal(await get(take),null)
await db.close()
console.log('PostgreSQL: migration x2, grants, isolation, CAS, claims, pause, recurrence and quota passed')
