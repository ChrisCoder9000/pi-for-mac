'use strict';

const base = 'https://pi-browser.chrisss.me/view/';
const prefix = '#v1=';
const copy = document.getElementById('copy');
const message = document.getElementById('status');
const fallback = document.getElementById('fallback');
let link = '';
let copyAttempt = 0;

// Match PiSnapshot.validate in Pi. Check the original excerpt as well as a
// single percent-decoding pass, so a link offered here can be imported by Pi.
function isShareable(title, text) {
  if (!/[^\p{White_Space}\uFEFF]/u.test(title) || /[\n-\r\u0085\u2028\u2029]/u.test(title)) return false;
  if (new TextEncoder().encode(title).length > 1024) return false;
  const blocked = /\b(?:file|data|javascript|blob|smb|ftp):|(?:^|[\s("'<])(?:~\/|\/(?:Users|Volumes|private|var|etc|tmp)\/)|(?:\/\/|\\\\)[^\s/?#]*@|\b(?:localhost|127\.\d+\.\d+\.\d+|0\.0\.0\.0|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(?:1[6-9]|2\d|3[01])\.\d+\.\d+)\b|\[::1\]/iu;
  const excerpt = title + '\n' + text;
  if (blocked.test(excerpt)) return false;
  try {
    return !blocked.test(decodeURIComponent(excerpt));
  } catch {
    // Like Foundation's removingPercentEncoding, keep the raw check for
    // ordinary text containing a literal percent sign.
    return true;
  }
}

function readSnapshot(hash) {
  // A valid fragment and the canonical prefix are both entirely ASCII.
  if (!hash.startsWith(prefix) || base.length + hash.length > 8192) return null;
  const encoded = hash.slice(prefix.length);
  if (!encoded || /[^A-Za-z0-9_-]/.test(encoded) || encoded.length % 4 === 1) return null;
  const base64 = encoded.replace(/-/g, '+').replace(/_/g, '/');
  const bytes = atob(base64);
  if (btoa(bytes).replace(/=+$/, '') !== base64) return null;

  const source = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true })
    .decode(Uint8Array.from(bytes, c => c.charCodeAt(0)));
  const doc = JSON.parse(source);
  if (!doc || typeof doc !== 'object' || Array.isArray(doc) || Object.keys(doc).length !== 3) return null;
  for (const key of ['kind', 'title', 'text']) {
    if (!Object.hasOwn(doc, key) || typeof doc[key] !== 'string' || /[\uD800-\uDFFF]/u.test(doc[key])) return null;
  }
  // JSON.parse collapses duplicate keys. Exactly three strings as keys and three
  // as values are allowed, counting escaped quotes within a string just once.
  if (source.match(/"(?:[^"\\]|\\.)*"/g)?.length !== 6) return null;
  if (doc.kind !== 'Note' && doc.kind !== 'Easel') return null;
  return isShareable(doc.title, doc.text) ? doc : null;
}

function render() {
  const hash = location.hash;
  let doc = null;
  try {
    doc = readSnapshot(hash);
  } catch {
    // Invalid base64, UTF-8 and JSON share the same non-reflecting error page.
  }

  copyAttempt++;
  link = doc ? base + hash : '';
  message.textContent = '';
  fallback.hidden = true;
  fallback.value = '';
  copy.hidden = !doc;
  document.getElementById('snapshot').hidden = !doc;
  document.getElementById('error').hidden = !!doc;
  for (const key of ['kind', 'title', 'text']) {
    document.getElementById(key).textContent = doc ? doc[key] : '';
  }
  document.getElementById('empty').hidden = !doc || !!doc.text;
}

copy.addEventListener('click', async () => {
  if (!link || link !== base + location.hash) return;
  const attempt = ++copyAttempt;
  fallback.hidden = true;
  message.textContent = '';
  try {
    await navigator.clipboard.writeText(link);
    if (attempt === copyAttempt) message.textContent = 'Snapshot link copied.';
  } catch {
    if (attempt !== copyAttempt) return;
    message.textContent = 'Copy the selected link below.';
    fallback.value = link;
    fallback.hidden = false;
    fallback.focus();
    fallback.select();
  }
});

window.addEventListener('hashchange', render);
render();
