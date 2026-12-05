// Capture d'une page du dépôt dans un navigateur réel (Chrome ou Edge sans fenêtre), par le protocole DevTools.
//   node web/capturer.mjs <page du dépôt> <sortie.png> [--requete "centre=-5.95,35.15&zoom=9"] [--attente 15000] [--carte]
//                         [--page-entiere | --element <sélecteur CSS>] [--echelle 2] [--pret <expression JS>]
// Sert le dépôt sur un port local, attend en temps réel (MapLibre dessine dans des workers), relève les erreurs de
// console, enregistre l'image. --carte : contrôle du critère « Page web » de It6, les couches risque et douars doivent
// être dessinées. --pret : attendre que l'expression soit vraie (--attente devient le délai maximal) ; --element :
// image recadrée sur cet élément ; --echelle : pixels par pixel CSS (2 = image nette pour un rapport ou un diaporama).
// Code de sortie 1 en cas d'erreur de console, d'exception, de page jamais prête ou de couche vide. Node 22 ou plus.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { extname, join, resolve } from 'node:path';

const args = process.argv.slice(2);
const option = (nom, defaut) => { const i = args.indexOf(nom); return i >= 0 ? args.splice(i, 2)[1] : defaut; };
const drapeau = nom => args.includes(nom) && Boolean(args.splice(args.indexOf(nom), 1));
const carte = drapeau('--carte');
const pageEntiere = drapeau('--page-entiere');   // toute la hauteur du contenu, pas seulement la fenêtre
const requete = option('--requete', '');
const attente = Number(option('--attente', '15000'));
const pret = option('--pret', '');
const element = option('--element', '');
const echelle = Number(option('--echelle', '1'));
const [page, sortie] = args;
if (!page || !sortie) { console.error('usage : node web/capturer.mjs <page> <sortie.png> [--requete …] [--attente ms] [--carte] [--page-entiere | --element sél.] [--echelle n] [--pret expr]'); process.exit(2); }

const NAVIGATEURS = [process.env.NAVIGATEUR, 'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', '/usr/bin/google-chrome', '/usr/bin/chromium',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'].filter(Boolean);
const navigateur = NAVIGATEURS.find(existsSync);
if (!navigateur) { console.error('aucun navigateur Chrome ou Edge trouvé (variable NAVIGATEUR)'); process.exit(2); }

// --- Serveur statique du dépôt
const RACINE = resolve(import.meta.dirname, '..');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.svg': 'image/svg+xml' };
const serveur = createServer((req, res) => {
  const chemin = join(RACINE, decodeURIComponent(new URL(req.url, 'http://x').pathname));
  if (!chemin.startsWith(RACINE) || !existsSync(chemin)) { res.writeHead(404).end(); return; }
  res.writeHead(200, { 'Content-Type': TYPES[extname(chemin)] ?? 'application/octet-stream' }).end(readFileSync(chemin));
}).listen(0);
const url = `http://localhost:${serveur.address().port}/${page.replace(/\\/g, '/')}${requete ? '?' + requete : ''}`;

// --- Navigateur sans fenêtre, piloté par DevTools
const port = 9300 + Math.floor(Math.random() * 600);
const nav = spawn(navigateur, ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${mkdtempSync(join(tmpdir(), 'capture-'))}`,
  '--enable-unsafe-swiftshader', '--use-angle=swiftshader', '--hide-scrollbars', 'about:blank'], { stdio: 'ignore' });
const pause = ms => new Promise(r => setTimeout(r, ms));
let cible;
for (let i = 0; i < 60 && !cible; i++) {
  await pause(250);
  try { cible = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(t => t.type === 'page'); } catch {}
}
if (!cible) { console.error('navigateur injoignable'); nav.kill(); process.exit(2); }

const ws = new WebSocket(cible.webSocketDebuggerUrl);
await new Promise(r => ws.addEventListener('open', r));
const erreurs = [];
let n = 0; const reponses = new Map();
ws.addEventListener('message', e => {
  const m = JSON.parse(e.data);
  if (m.id && reponses.has(m.id)) { reponses.get(m.id)(m.result ?? m); reponses.delete(m.id); }
  if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error')
    erreurs.push('console : ' + m.params.args.map(a => a.value ?? a.description).join(' ').split('\n')[0]);
  if (m.method === 'Runtime.exceptionThrown')
    erreurs.push('exception : ' + (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text).split('\n')[0]);
  if (m.method === 'Log.entryAdded' && m.params.entry.level === 'error')
    erreurs.push('réseau : ' + m.params.entry.text + ' ' + (m.params.entry.url ?? ''));
});
const cdp = (method, params = {}) => new Promise(r => { const id = ++n; reponses.set(id, r); ws.send(JSON.stringify({ id, method, params })); });

await cdp('Runtime.enable'); await cdp('Log.enable'); await cdp('Page.enable');
await cdp('Emulation.setDeviceMetricsOverride', { width: 1400, height: 900, deviceScaleFactor: echelle, mobile: false });
await cdp('Page.navigate', { url });
const evaluer = async expression => (await cdp('Runtime.evaluate', { expression, returnByValue: true })).result?.value;
if (pret) {
  const fin = Date.now() + attente;
  let ok = false;
  while (!ok && Date.now() < fin) { await pause(200); ok = await evaluer(`Boolean(${pret})`) === true; }
  if (!ok) erreurs.push(`page pas prête après ${attente} ms : ${pret}`);
} else await pause(attente);

let echec = erreurs.length > 0;
if (carte) {
  const r = await cdp('Runtime.evaluate', { returnByValue: true, expression: `JSON.stringify(Object.fromEntries(
    ['risque', 'douars', 'alertes'].map(id => [id, carte.getLayer(id) ? carte.queryRenderedFeatures({ layers: [id] }).length : -1])))` });
  const rendu = JSON.parse(r.result?.value ?? '{}');
  console.log(`entités dessinées : risque ${rendu.risque}, douars ${rendu.douars}, alertes ${rendu.alertes}`);
  if (!(rendu.risque > 0 && rendu.douars > 0 && rendu.alertes >= 0)) echec = true;
}
let cadre;
if (pageEntiere) {
  const { cssContentSize: t } = await cdp('Page.getLayoutMetrics');
  cadre = { x: 0, y: 0, width: Math.ceil(t.width), height: Math.ceil(t.height), scale: 1 };
} else if (element) {
  const r = JSON.parse(await evaluer(`JSON.stringify((e => e && e.getBoundingClientRect())(document.querySelector(${JSON.stringify(element)})))`) ?? 'null');
  if (r && r.width > 0) cadre = { x: r.x, y: r.y, width: Math.ceil(r.width), height: Math.ceil(r.height), scale: 1 };
  else { erreurs.push(`élément absent ou vide : ${element}`); echec = true; }
}
const image = await cdp('Page.captureScreenshot', { format: 'png', ...(cadre && { clip: cadre, captureBeyondViewport: true }) });
writeFileSync(sortie, Buffer.from(image.data, 'base64'));
erreurs.forEach(e => console.log(e));
console.log(`${echec ? 'ÉCHEC' : 'OK'} · ${url} → ${sortie}`);
ws.close(); nav.kill(); serveur.close();
process.exit(echec ? 1 : 0);
