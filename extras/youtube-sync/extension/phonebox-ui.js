// Adds a small "Extensions" button to the PhoneBox settings page's top bar (left of the language menu). The page
// itself is built into the PhoneBox agent and cannot be changed, so the button comes from this extension; the
// extensions page is opened by the background worker (a page cannot open chrome:// addresses).
(() => {
  const add = () => {
    if (document.getElementById('pbExtensions')) return true;
    const lang = document.getElementById('langSel');
    if (!lang) return false;
    const button = document.createElement('button');
    button.id = 'pbExtensions';
    button.className = 'btn';
    button.type = 'button';
    button.textContent = '🧩';
    button.title = 'Tarayıcı eklentileri';
    button.setAttribute('aria-label', 'Tarayıcı eklentileri');
    button.style.cssText = 'padding:5px 9px;font-size:14px;line-height:1';
    button.addEventListener('click', () => chrome.runtime.sendMessage({ type: 'openExtensions' }).catch(() => {}));
    lang.before(button);
    return true;
  };
  if (!add()) new MutationObserver((_, observer) => { if (add()) observer.disconnect(); }).observe(document.documentElement, { childList: true, subtree: true });
})();
