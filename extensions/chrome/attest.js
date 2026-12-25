(() => {
  'use strict';
  if (globalThis.__keevaAttestInstalled || !chrome.runtime?.id) return;
  globalThis.__keevaAttestInstalled = true;
  chrome.runtime.onMessage.addListener((msg, sender, respond) => {
    if (!chrome.runtime?.id || sender.id !== chrome.runtime.id || sender.tab) return;
    if (msg?.action === 'document' && msg.op === 'attest') {
      try {
        Promise.resolve(chrome.runtime.sendMessage({ action: 'identity' })).then(respond, () => respond(null));
      } catch {
        respond(null);
      }
      return true;
    }
  });
})();
