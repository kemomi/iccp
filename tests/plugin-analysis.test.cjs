const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const core=require('../extension/icsakura/analysis-core.js');
test('local trend uses observed values, preserves zero, excludes missing, sync sends only selected changed fields',()=>{
 const a=core.add({models:{},history:[]},[{part:'DEMO-1',qty:10,market_stock:100,monthly:5,price:3.5},{part:'DEMO-2',qty:0}], '2026-12-23T01:00:00.000Z');
 assert.equal(a.models['DEMO-2'].qty,0);
 const b=core.add(a,[{part:'DEMO-1',monthly:8,market_stock:150}], '2026-12-23T02:00:00.000Z');
 assert.equal(b.models['DEMO-1'].qty,10);assert.equal(b.models['DEMO-1'].field_times.qty,'2026-12-23T01:00:00.000Z');assert.equal(b.models['DEMO-2'].field_times.qty,'2026-12-23T01:00:00.000Z');
 const migrated=core.migrate({models:{'DEMO-1':{qty:10,updated:'2026-12-23T02:00:00.000Z'}},history:b.history});assert.equal(migrated.models['DEMO-1'].field_times.qty,'2026-12-23T01:00:00.000Z');
 assert.deepEqual(core.points(b.history,'DEMO-1','price').map(x=>x.value),[3.5]);
 assert.deepEqual(core.change(core.points(b.history,'DEMO-1','monthly')),{delta:3,percent:60});
 assert.deepEqual(core.payload(b,['DEMO-1']),[{part:'DEMO-1',qty:10,market_stock:150,monthly:8,price:3.5,field_recorded_at:{qty:'2026-12-23T01:00:00.000Z',market_stock:'2026-12-23T02:00:00.000Z',monthly:'2026-12-23T02:00:00.000Z',price:'2026-12-23T01:00:00.000Z'}}]);
 b.models['DEMO-1'].pendingFields={};b.models['DEMO-1'].pending=false;
 const c=core.add(b,[{part:'DEMO-1',market_stock:0}],'2026-12-23T03:00:00.000Z');
 assert.deepEqual(core.payload(c,['DEMO-1']),[{part:'DEMO-1',market_stock:0,field_recorded_at:{market_stock:'2026-12-23T03:00:00.000Z'}}]);
 assert.equal(core.add(c,[{part:'DEMO-1',qty:0}],'2026-12-23T04:00:00.000Z').models['DEMO-1'].field_times.qty,'2026-12-23T04:00:00.000Z');
 assert.throws(()=>core.add(c,[{part:'DEMO-1',qty:-1}]),/格式/);
 assert.throws(()=>core.add(c,[{part:'DEMO-1'},{part:'demo-1'}]),/重复/);
});
test('extension only requests access to own domain, uses no third-party content scripts',()=>{
 const m=JSON.parse(fs.readFileSync(path.join(__dirname,'../extension/icsakura/manifest.json')));
 assert.deepEqual(m.host_permissions,['https://ic.oksakura.com/*']);assert.deepEqual(m.permissions,['storage']);assert.equal(m.content_scripts,undefined);
});
