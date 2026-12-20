const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname,'../../Public/nav.js'),'utf8').split('// Shared customer/staff appearance preference.')[0];
function setup(query) {
  const handlers = {}, calls = [];
  const location = {search:query, origin:'https://example.com', href:'https://example.com/menu'+query};
  const window = {fetch: async (...args) => {calls.push(args); return new Response('ok');}};
  const navigator = {sendBeacon:()=>false};
  vm.runInNewContext(source,{window,navigator,location,URL,URLSearchParams,Response,document:{addEventListener:(name,fn)=>handlers[name]=fn}});
  return {window,navigator,location,handlers,calls};
}
test('preview blocks writes but allows reads', async()=>{
  const c=setup('?staffPreview=1');
  assert.equal((await c.window.fetch('/api/orders',{method:'POST'})).status,403);
  assert.equal((await c.window.fetch('/api/menu')).status,200);
  assert.equal(c.calls.length,1);
  assert.equal(c.navigator.sendBeacon(),true);
});
test('preview navigation retains context and blocks external links',()=>{
  const c=setup('?staffPreview=1&table=12&card=hh&prices=1');
  let prevented=false;
  c.handlers.click({target:{closest:()=>({href:'https://example.com/drinks'})},preventDefault:()=>prevented=true});
  assert.ok(prevented);
  const url=new URL(c.location.href);
  assert.equal(url.searchParams.get('staffPreview'),'1');
  assert.equal(url.searchParams.get('card'),'hh');
  assert.equal(url.searchParams.get('table'),'12');
  c.handlers.click({target:{closest:()=>({href:'https://outside.example/'})},preventDefault:()=>{}});
  assert.equal(c.location.href,url.href);
});
test('ordinary customer fetch is not intercepted',async()=>{
  const c=setup('');
  await c.window.fetch('/api/orders',{method:'POST'});
  assert.equal(c.calls.length,1);
});
