// Publish new battles onto main, even when the other machine pushed first.
//   node deploy/publish.mjs "<commit message>"
// The Mac and GitHub both append to replay/index.json and replay/ladder.json, so a plain rebase conflicts. Instead:
// take main's latest copies, add this machine's new entries, commit on top of main, push; retry if main moved again.
// A battle main already has (the other machine fought it) is left out. Exit 0 = published or nothing to do.
import { execSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'

const R = 'client/public/replay'
const sh = (c) => execSync(c, { encoding: 'utf8', maxBuffer: 1e8 })
const at = (rev, f) => { try { return JSON.parse(sh(`git show ${rev}:${R}/${f}`)) } catch { return [] } }
const msg = process.argv[2] ?? 'battles'
const mineIdx = JSON.parse(readFileSync(`${R}/index.json`, 'utf8'))
const mineLad = JSON.parse(readFileSync(`${R}/ladder.json`, 'utf8'))
const base = new Set(at('HEAD', 'index.json').map((e) => e.id))
const fresh = mineIdx.filter((e) => !base.has(e.id))
if (!fresh.length) { console.log('nothing new to publish'); process.exit(0) }

for (let t = 1; t <= 5; t++) {
  sh('git fetch -q origin main')
  const idx = at('origin/main', 'index.json'), lad = at('origin/main', 'ladder.json')
  const have = new Set(idx.map((e) => e.id))
  const ids = fresh.map((e) => e.id).filter((id) => !have.has(id))
  for (const e of fresh) if (have.has(e.id)) console.log(`${e.id} is already on main (fought elsewhere): left out`)
  if (!ids.length) process.exit(0)
  for (const id of ids) {
    idx.push(fresh.find((e) => e.id === id))
    const row = mineLad.flatMap((d) => d.battles.map((b) => [d.date, b])).find(([, b]) => b.id === id)
    if (!row) continue // a daily battle: index only
    const day = lad.find((d) => d.date === row[0]) ?? (lad.push({ date: row[0], battles: [] }), lad.at(-1))
    day.battles.push(row[1])
  }
  lad.sort((a, b) => a.date.localeCompare(b.date))
  sh('git reset -q origin/main') // HEAD = main; this machine's battle folders stay in the working tree
  writeFileSync(`${R}/index.json`, JSON.stringify(idx))
  writeFileSync(`${R}/ladder.json`, JSON.stringify(lad.slice(-30)))
  sh(`git add ${ids.map((id) => `${R}/${id}`).join(' ')} ${R}/index.json ${R}/ladder.json`)
  sh(`git commit -qm ${JSON.stringify(`${msg} (${ids.join(', ')})`)}`)
  try { sh('git push -q origin HEAD:main'); console.log(`published ${ids.join(', ')}`); process.exit(0) }
  catch { console.error(`push ${t} rejected: main moved, merging again`); sh('sleep 5') }
}
console.error('couldn\'t publish'); process.exit(1)
