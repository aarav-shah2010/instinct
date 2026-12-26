// Used by roundtrip.sh.
import { writeFileSync, mkdirSync } from 'node:fs'
import { Learner } from './engine.js'
import { skillFile } from './explain.js'
import { DOCUMENTS, LATER, TABLE, fileItem, csv, rowItem } from './world.js'

const items=DOCUMENTS.map(d=>fileItem({...d,name:d.name.replace('.pdf','.txt')})),R=items.map(i=>i.rec); const rules=new Learner().learn([{input:R[0],output:'Invoices/2026-03 Northwind Paper.txt'},{input:R[4],output:'Invoices/2025-12 Marigold Catering.txt'}],R)
const out=process.argv[2]; mkdirSync(out+'/in',{recursive:true}); const want={}; for(const d of [...DOCUMENTS,...LATER]){const n=d.name.replace('.pdf','.txt');writeFileSync(out+'/in/'+n,d.lines.join('\n'));want[n]=rules.predict(fileItem({...d,name:n}).rec).output}
writeFileSync(out+'/want.json',JSON.stringify(want)); writeFileSync(out+'/files.instinct',skillFile({name:'From the browser',rules,note:'Taught in the browser'}))
const t=csv(TABLE),ri=t.rows.map(r=>rowItem(t,r)),rr=ri.map(i=>i.rec),tr=new Learner({always:0}).learn([{input:rr[0],output:'1140'},{input:rr[1],output:'825'}],rr); writeFileSync(out+'/t.csv',TABLE); writeFileSync(out+'/table.instinct',skillFile({name:'Totals from the browser',rules:tr,note:'Taught in the browser',table:{header:t.header,column:'Total'}}))
