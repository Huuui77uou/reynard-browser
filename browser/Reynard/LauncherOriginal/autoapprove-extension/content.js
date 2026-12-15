/* Muse Launcher auto-approve content script (Gecko built-in extension).
 * Same click logic as the original WKWebView injection: poll every 1.2s for
 * approval buttons, click "always allow / allow / review", never deny/history.
 * Disabled by default; native side sends {action:"setEnabled", enabled:bool}
 * over the "museAutoApprove" native port according to the L0-L3 setting. */
(function () {
  if (window.__mlApproveExt) return;
  window.__mlApproveExt = true;

  let enabled = false;
  let timer = null;
  let port = null;

  const bad = ["拒绝", "不允许", "历史", "Deny", "Reject", "History", "Decline"];
  const good = ["始终允许", "Always allow", "Always Allow", "允许", "Allow", "审核", "Approve", "Review"];

  function tick() {
    if (!enabled) return;
    try {
      const els = [...document.querySelectorAll("button,[role=button]")];
      for (const g of good) {
        const el = els.find(e => {
          const t = (e.innerText || e.textContent || "").trim();
          return t.includes(g) && !bad.some(b => t.includes(b)) && e.offsetParent !== null;
        });
        if (el) { el.click(); break; }
      }
    } catch (e) {}
  }

  function setEnabled(v) {
    enabled = !!v;
    if (enabled && !timer) {
      timer = setInterval(tick, 1200);
      tick();
    } else if (!enabled && timer) {
      clearInterval(timer);
      timer = null;
    }
  }

  function connect() {
    try {
      port = browser.runtime.connectNative("museAutoApprove");
    } catch (e) {
      port = null;
      return;
    }
    port.onMessage.addListener(message => {
      if (message && message.action === "setEnabled") {
        setEnabled(message.enabled);
      }
    });
    port.onDisconnect.addListener(() => {
      port = null;
      setEnabled(false);
      // SPA / bfcache restore: reconnect so native can resend state.
      setTimeout(connect, 1000);
    });
    // Ask native for current state (covers extension installed after load).
    try { port.postMessage({ action: "getState" }); } catch (e) {}
  }

  connect();
})();
