// Reports the YouTube player of this tab (video id, time, paused, speed) to the extension's background worker, which
// forwards it to the sync server only when this tab is the linked one.
(() => {
  // the newest copy wins: injecting again (on link, or after the extension is reloaded) retires the older copy
  const me = {};
  window.__phoneboxYtSync = me;
  const current = () => window.__phoneboxYtSync === me;

  const videoId = () => {
    const u = new URL(location.href);
    if (u.pathname === '/watch') return u.searchParams.get('v');
    const m = u.pathname.match(/^\/(shorts|live|embed)\/([\w-]{11})/);
    return m ? m[2] : null;
  };
  const video = () => document.querySelector('#movie_player video, video.html5-main-video') || document.querySelector('video');

  let alive = true;
  const report = () => {
    if (alive && !current()) { alive = false; clearInterval(timer); }
    if (!alive) return;
    const v = video();
    const ad = !!document.querySelector('#movie_player.ad-showing');
    const state = {
      type: 'state',
      id: videoId(),
      t: v && !ad ? v.currentTime : null,
      paused: !v || v.paused || v.ended || ad,
      rate: v ? v.playbackRate : 1,
    };
    try {
      chrome.runtime.sendMessage(state).catch(() => {});
    } catch (_) {
      alive = false; // the extension was reloaded: this copy of the script is orphaned
      clearInterval(timer);
    }
  };

  // media events do not bubble, but they reach a capturing listener on the document
  for (const ev of ['play', 'pause', 'seeked', 'ratechange', 'loadedmetadata', 'ended']) document.addEventListener(ev, report, true);
  document.addEventListener('yt-navigate-finish', report);

  // "next" / "prev" from the phone: the player's own buttons (playlist or up next), the next or previous Short, and
  // for "prev" outside a playlist the video watched before (browser history)
  const shown = (el) => el && el.offsetParent !== null && getComputedStyle(el).display !== 'none';
  chrome.runtime.onMessage.addListener((msg) => {
    if (msg?.type !== 'cmd' || !['next', 'prev'].includes(msg.cmd) || !current()) return;
    const next = msg.cmd === 'next';
    if (location.pathname.startsWith('/shorts/')) {
      const nav = document.querySelector(next ? '#navigation-button-down button, #navigation-button-down' : '#navigation-button-up button, #navigation-button-up');
      if (nav) nav.click();
    } else {
      const button = document.querySelector(next ? '#movie_player .ytp-next-button' : '#movie_player .ytp-prev-button');
      if (shown(button)) button.click();
      else if (next) document.dispatchEvent(new KeyboardEvent('keydown', { key: 'N', code: 'KeyN', keyCode: 78, shiftKey: true, bubbles: true }));
      else history.back();
    }
    setTimeout(report, 300);
  });
  const timer = setInterval(report, 1000);
  report();
})();
