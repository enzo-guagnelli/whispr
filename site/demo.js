// Vraie démo au micro. Elle remplace la simulation si le navigateur sait faire tourner le modèle.
const { key, bar, bars, show, hint, tryIt, stopSimulation } = window.demo;
const MIN = 0.3, MAX = 30, SILENCE = 0.004;
let worker, stream, context, recorder, analyser, chunks = [], recording = false, busy = false, frame, limit;

const adapter = await navigator.gpu?.requestAdapter().catch(() => null);
if (!window.demo.mobile && navigator.mediaDevices && adapter?.features.has('shader-f16')) {
  hint.textContent = 'Simulation. Pour parler vraiment, charge le modèle de l’app dans ton navigateur : environ 400 Mo, une seule fois.';
  tryIt.hidden = false;
  tryIt.addEventListener('click', start);
}

async function start() {
  tryIt.disabled = true;
  try {
    stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1 } });
  } catch {
    tryIt.disabled = false;
    hint.textContent = 'Autorise le micro dans ton navigateur, puis réessaie.';
    return;
  }
  stream.getTracks().forEach(t => t.enabled = false);
  stopSimulation();
  show('Le modèle se télécharge…');
  key.disabled = true;
  worker = new Worker(new URL('demo-worker.js', import.meta.url), { type: 'module' });
  worker.onerror = () => fail();
  worker.onmessage = ({ data }) => ({ progress, ready, text, error })[data.type](data);
  worker.postMessage({ type: 'load' });
}

function progress({ value }) {
  tryIt.textContent = value < 100 ? `Chargement ${Math.floor(value)} %` : 'Préparation…';
  bar.classList.add('on');
  bars.forEach((b, i) => b.style.opacity = i < value / 100 * bars.length ? 1 : .3);
}

async function ready() {
  context = new AudioContext();
  const source = context.createMediaStreamSource(stream);
  analyser = context.createAnalyser();
  analyser.fftSize = 512;
  source.connect(analyser);
  tryIt.hidden = true;
  key.disabled = false;
  rest();
  show('À toi. Dis une phrase.');
  hint.textContent = 'Maintiens la touche, ici ou ⌘ droite sur ton clavier, et parle. Ta voix reste dans ton navigateur.';

  key.addEventListener('pointerdown', e => { key.setPointerCapture(e.pointerId); press(); });
  for (const type of ['pointerup', 'pointercancel', 'blur']) key.addEventListener(type, release);
  key.addEventListener('contextmenu', e => e.preventDefault());
  const held = e => e.code === 'MetaRight' || (e.target === key && (e.key === ' ' || e.key === 'Enter'));
  addEventListener('keydown', e => {
    if (held(e)) { if (e.key !== 'Meta') e.preventDefault(); if (!e.repeat) press(); }
    else if (recording) release(null, true); // Échap ou un raccourci : on annule
  });
  addEventListener('keyup', e => held(e) && release());
  addEventListener('blur', () => release(null, true));
}

function press() {
  if (recording || busy) return;
  recording = true;
  context.resume();
  stream.getTracks().forEach(t => t.enabled = true);
  chunks = [];
  recorder = new MediaRecorder(stream);
  recorder.ondataavailable = e => chunks.push(e.data);
  recorder.start();
  key.classList.add('on'); bar.classList.add('on');
  show('');
  draw();
  limit = setTimeout(release, MAX * 1000);
}

function release(event, cancel = false) {
  if (!recording) return;
  recording = false;
  clearTimeout(limit);
  key.classList.remove('on');
  rest();
  recorder.onstop = () => {
    stream.getTracks().forEach(t => t.enabled = false);
    if (cancel) show('Annulé.'); else transcribe(new Blob(chunks, { type: recorder.mimeType }));
  };
  recorder.stop();
}

async function transcribe(blob) {
  busy = true;
  try {
    const sound = await context.decodeAudioData(await blob.arrayBuffer());
    const offline = new OfflineAudioContext(1, Math.max(1, Math.ceil(sound.duration * 16000)), 16000);
    const node = offline.createBufferSource();
    node.buffer = sound;
    node.connect(offline.destination);
    node.start();
    const audio = (await offline.startRendering()).getChannelData(0);
    const level = Math.sqrt(audio.reduce((sum, x) => sum + x * x, 0) / audio.length);
    if (sound.duration < MIN || level < SILENCE) return text({ text: '' });
    show('…');
    worker.postMessage({ type: 'audio', audio }, [audio.buffer]);
  } catch {
    text({ text: '' });
  }
}

function text({ text }) {
  busy = false;
  show(text || 'Je n’ai rien entendu. Maintiens la touche pendant que tu parles.');
}

function error({ step }) {
  if (step === 'load') return fail();
  busy = false;
  show('Ça n’a pas marché. Réessaie.');
}

function fail() {
  worker?.terminate();
  stream?.getTracks().forEach(t => t.stop());
  key.disabled = true;
  tryIt.hidden = true;
  rest();
  show('Le modèle n’a pas pu se charger ici.');
  hint.textContent = 'Recharge la page pour revoir la simulation, ou essaie directement l’app.';
}

function rest() {
  cancelAnimationFrame(frame);
  bar.classList.remove('on');
  bars.forEach(b => { b.style.height = '6px'; b.style.opacity = ''; });
}

// La barre suit les fréquences de la voix, les graves au centre.
function draw() {
  const data = new Uint8Array(analyser.frequencyBinCount);
  const step = () => {
    analyser.getByteFrequencyData(data);
    const middle = (bars.length - 1) / 2;
    bars.forEach((b, i) => b.style.height = 6 * (1 + Math.round(data[2 + Math.round(Math.abs(i - middle) * 4)] / 255 * 8)) + 'px');
    frame = requestAnimationFrame(step);
  };
  step();
}
