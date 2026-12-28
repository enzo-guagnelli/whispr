// Fait tourner Cohere Transcribe 2 Nano, le modèle par défaut de l'app, dans le navigateur.
// La voix ne sort pas de la page : seul le modèle est téléchargé, puis gardé en cache.
import { pipeline } from 'https://cdn.jsdelivr.net/npm/@huggingface/transformers@4.4.0-next.4/dist/transformers.min.js';

const options = { language: 'fr', transcript_mode: 'clean' }; // mêmes réglages que l'app
let asr;

self.onmessage = async ({ data }) => {
  try {
    if (data.type === 'load') {
      asr = await pipeline('automatic-speech-recognition', 'onnx-community/cohere-transcribe-2.0-nano-ONNX', {
        device: 'webgpu',
        dtype: 'q4f16',
        progress_callback: p => p.status === 'progress_total' && postMessage({ type: 'progress', value: p.progress }),
      });
      await asr(new Float32Array(16000), { ...options, max_new_tokens: 8 }); // prépare la carte graphique
      postMessage({ type: 'ready' });
    } else {
      const { text } = await asr(data.audio, options);
      postMessage({ type: 'text', text });
    }
  } catch (e) {
    postMessage({ type: 'error', step: data.type, message: String(e?.message ?? e) });
  }
};
