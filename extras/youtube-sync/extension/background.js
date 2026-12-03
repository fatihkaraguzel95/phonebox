// Clicking the toolbar button links the current tab to the phone (or unlinks it). Only the linked tab's player state
// goes to the sync server on this computer.
const SERVER = 'http://localhost:8766';

const getLinked = async () => (await chrome.storage.session.get('tab')).tab ?? null;

// returns the server's answer ({ cmd } for a command from the phone), or null when the server is not running
async function post(path, body) {
  try {
    const r = await fetch(SERVER + path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
    return await r.json().catch(() => ({}));
  } catch (_) {
    return null;
  }
}

async function showBadge(tabId, on) {
  await chrome.action.setBadgeBackgroundColor({ color: '#22c55e' });
  await chrome.action.setBadgeText({ text: on ? 'ON' : '' });
  await chrome.action.setTitle({ title: on ? 'Telefona bağlı — bağlantıyı kesmek için tıklayın' : 'Bu sekmeyi telefona bağla' });
}

async function unlink() {
  await chrome.storage.session.remove('tab');
  await showBadge(null, false);
  await post('/link', { on: false });
}

chrome.action.onClicked.addListener(async (tab) => {
  if ((await getLinked()) === tab.id) { await unlink(); return; }
  if (!/^https:\/\/(www|m)\.youtube\.com\//.test(tab.url || '')) {
    await chrome.action.setBadgeBackgroundColor({ color: '#ef4444' });
    await chrome.action.setBadgeText({ text: 'YT?' });
    setTimeout(async () => showBadge(null, (await getLinked()) !== null), 2000);
    return;
  }
  if (!(await post('/link', { on: true }))) {
    await chrome.action.setBadgeBackgroundColor({ color: '#ef4444' });
    await chrome.action.setBadgeText({ text: 'ERR' });
    return;
  }
  await chrome.storage.session.set({ tab: tab.id });
  await showBadge(tab.id, true);
  // a tab opened before the extension was installed has no content script yet
  try { await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['content.js'] }); } catch (_) {}
});

chrome.runtime.onMessage.addListener((msg, sender) => {
  // the 🧩 button on the PhoneBox settings page; Brave, Edge, Vivaldi and Opera map chrome:// to their own pages
  if (msg?.type === 'openExtensions') { chrome.tabs.create({ url: 'chrome://extensions', index: sender.tab ? sender.tab.index + 1 : undefined }); return; }
  if (msg?.type !== 'state' || !sender.tab) return;
  getLinked().then(async (linked) => {
    if (linked !== sender.tab.id) return;
    const answer = await post('/state', msg);
    if (answer?.cmd) chrome.tabs.sendMessage(linked, { type: 'cmd', cmd: answer.cmd }).catch(() => {});
  });
});

// after an install or a reload, tabs that were already open still run the old content script (or none): give them
// the new one
chrome.runtime.onInstalled.addListener(async () => {
  for (const tab of await chrome.tabs.query({ url: ['https://www.youtube.com/*', 'https://m.youtube.com/*'] })) {
    try { await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['content.js'] }); } catch (_) {}
  }
});

chrome.tabs.onRemoved.addListener(async (tabId) => { if ((await getLinked()) === tabId) await unlink(); });

// the badge follows the linked tab only
chrome.tabs.onActivated.addListener(async () => showBadge(null, (await getLinked()) !== null));
