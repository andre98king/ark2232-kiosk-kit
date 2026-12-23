// Kiosk slider input fix per WebKitGTK < 2.52 / HAOS Kiosk Display 1.3.2.
// 1) Slider luminosità e colore Mushroom: gestiti direttamente (calcolo valore
//    dalla X del dito + eventi change/current-change), senza Hammer.js.
//    Funziona anche dopo off/on luce e applica davvero luminosità/colore.
//    Robusto rispetto a sequenze evento incomplete di WebKitGTK (dopo reboot
//    possono mancare mouseup/mousedown): usa pointerdown/mousedown, move con
//    buttons premuto, click e up; scarta sessioni rimaste appese sul controllo
//    precedente (es. luminosità -> colore).
// 2) Altri slider (number/select, HA control slider): gli eventi nativi
//    incoerenti vengono rigenerati come PointerEvent "touch" puliti per Hammer.
(() => {
  const HOSTS = [
    "HA-CONTROL-SLIDER",
    "HA-HS-COLOR-PICKER",
    "HA-CONTROL-SCRUBBER",
    "MUSHROOM-SLIDER",
  ];
  const SYNTH_ID = 1000;
  const pathOf = (e) => (e.composedPath ? e.composedPath() : []);
  const pathHasHost = (e) => {
    const path = pathOf(e);
    return path.some((n) => n && n.tagName && HOSTS.includes(n.tagName));
  };
  const findHost = (e) => {
    const path = pathOf(e);
    return path.find((n) => n && n.tagName && HOSTS.includes(n.tagName));
  };
  const directKind = (e) => {
    const path = pathOf(e);
    if (!path.some((n) => n && n.tagName === "MUSHROOM-SLIDER")) return null;
    if (
      path.some(
        (n) => n && n.tagName === "MUSHROOM-LIGHT-BRIGHTNESS-CONTROL"
      )
    )
      return "brightness";
    if (
      path.some((n) => n && n.tagName === "MUSHROOM-LIGHT-COLOR-CONTROL")
    )
      return "color";
    return null;
  };
  const pickTarget = (e, host) => {
    const deepest = pathOf(e)[0] || e.target;
    if (host && host.tagName === "MUSHROOM-SLIDER") {
      const inner = host.shadowRoot && host.shadowRoot.getElementById("slider");
      if (inner) return inner;
    }
    return deepest;
  };
  const fire = (target, type, x, y) => {
    if (!target) return;
    target.dispatchEvent(
      new PointerEvent(type, {
        bubbles: true,
        composed: true,
        cancelable: true,
        pointerId: SYNTH_ID,
        pointerType: "touch",
        isPrimary: true,
        button: 0,
        buttons: type === "pointerup" || type === "pointercancel" ? 0 : 1,
        clientX: x,
        clientY: y,
        screenX: x,
        screenY: y,
      })
    );
  };

  // --- Direct Mushroom sliders (brightness + color) ------------------------
  let direct = null; // { host, kind, compute, last, started, lastSent, lastSentValue }

  const startDirect = (clientX, host, kind) => {
    const inner = host.shadowRoot && host.shadowRoot.getElementById("slider");
    if (!inner) return false;
    const rect = inner.getBoundingClientRect();
    if (rect.width <= 0) return false;
    const min = host.min != null ? Number(host.min) : 0;
    const max = host.max != null ? Number(host.max) : 100;
    const step = host.step != null ? Number(host.step) : 1;
    const compute = (x) => {
      const pct = Math.max(0, Math.min(1, (x - rect.left) / rect.width));
      let val = min + pct * (max - min);
      val = Math.round(val / step) * step;
      return Math.max(min, Math.min(max, val));
    };
    direct = {
      host,
      kind,
      compute,
      last: compute(clientX),
      started: performance.now(),
      lastSent: 0,
      lastSentValue: null,
    };
    updateDirect(clientX, true);
    return true;
  };
  const sendDirectChange = (val) => {
    if (!direct) return;
    direct.lastSent = performance.now();
    direct.lastSentValue = val;
    direct.host.dispatchEvent(
      new CustomEvent("change", { detail: { value: val } })
    );
  };
  const updateDirect = (clientX, force = false) => {
    if (!direct) return;
    const val = direct.compute(clientX);
    direct.last = val;
    try {
      direct.host.value = val;
    } catch (_e) {}
    if (direct.kind === "brightness") {
      direct.host.dispatchEvent(
        new CustomEvent("current-change", { detail: { value: val } })
      );
    }
    const now = performance.now();
    if (force || now - direct.lastSent >= 180) {
      sendDirectChange(val);
    }
  };
  const endDirect = () => {
    if (!direct) return;
    const d = direct;
    if (d.kind === "brightness") {
      d.host.dispatchEvent(
        new CustomEvent("current-change", { detail: { value: undefined } })
      );
    }
    if (d.last !== d.lastSentValue) {
      sendDirectChange(d.last);
    }
    direct = null;
  };
  const cancelDirect = () => {
    direct = null;
  };

  // --- Generic Hammer slider bridge (number/select/color picker/etc.) ------
  let session = null; // { target, host, source, x, y }
  let lastTouch = 0;

  const start = (e, source) => {
    const host = findHost(e);
    if (!host) return false;
    const target = pickTarget(e, host);
    const x = e.clientX;
    const y = e.clientY;
    session = { target, host, source, x, y };
    fire(target, "pointerdown", x, y);
    return true;
  };
  const move = (e) => {
    if (!session) return;
    const x = e.clientX;
    const y = e.clientY;
    session.x = x;
    session.y = y;
    fire(session.target, "pointermove", x, y);
  };
  const end = (e) => {
    if (!session) return;
    const s = session;
    session = null;
    const x = typeof e.clientX === "number" ? e.clientX : s.x;
    const y = typeof e.clientY === "number" ? e.clientY : s.y;
    fire(s.target, "pointerup", x, y);
  };

  // Real TouchEvent path (only for devices where WebKit does emit touch events)
  addEventListener(
    "touchstart",
    (e) => {
      if (!pathHasHost(e)) return;
      if (e.touches.length !== 1) return;
      const host = findHost(e);
      const kind = directKind(e);
      if (kind && host) {
        lastTouch = performance.now();
        if (direct) cancelDirect();
        startDirect(e.touches[0].clientX, host, kind);
        if (direct) e.preventDefault();
        return;
      }
      start(e.touches[0], "touch");
      lastTouch = performance.now();
      if (session) e.preventDefault();
    },
    { capture: true, passive: false }
  );
  addEventListener(
    "touchmove",
    (e) => {
      lastTouch = performance.now();
      if (direct) {
        updateDirect(e.touches[0].clientX);
        e.preventDefault();
        return;
      }
      if (!session || session.source !== "touch") return;
      move(e.touches[0]);
      e.preventDefault();
    },
    { capture: true, passive: false }
  );
  for (const type of ["touchend", "touchcancel"]) {
    addEventListener(
      type,
      (e) => {
        lastTouch = performance.now();
        if (direct) {
          endDirect();
          return;
        }
        if (!session || session.source !== "touch") return;
        const t = e.changedTouches && e.changedTouches[0];
        end(t || e);
      },
      { capture: true }
    );
  }

  // Native pointer/mouse events from the touchscreen or a mouse.
  const onNative = (e) => {
    // Leave our own synthetic PointerEvents untouched: they must reach Hammer.
    if (
      !e.isTrusted &&
      e.pointerType === "touch" &&
      e.pointerId === SYNTH_ID
    ) {
      return;
    }
    if (!pathHasHost(e)) return;

    // Block native pointer/mouse/click events from reaching Hammer or
    // triggering card tap actions while interacting with a slider.
    e.stopImmediatePropagation();

    const now = performance.now();
    if (session && session.source === "touch") {
      lastTouch = now;
      return;
    }
    if (!session && !direct && now - lastTouch < 1000) return;

    const type = e.type;
    const kind = directKind(e);
    if (kind) {
      const host = findHost(e);
      if (!host) return;

      if (type === "pointerdown" || type === "mousedown") {
        if (
          direct &&
          direct.host === host &&
          direct.kind === kind &&
          now - direct.started < 400
        ) {
          return;
        }
        if (direct) cancelDirect();
        startDirect(e.clientX, host, kind);
        return;
      }

      if (type === "pointermove" || type === "mousemove") {
        if (direct && (direct.host !== host || direct.kind !== kind)) {
          cancelDirect();
        }
        if (!direct) {
          if (!(e.buttons & 1)) return;
          startDirect(e.clientX, host, kind);
        } else {
          updateDirect(e.clientX);
        }
        return;
      }

      if (type === "click") {
        if (direct && direct.host === host && direct.kind === kind) {
          updateDirect(e.clientX, true);
          endDirect();
        } else {
          if (direct) cancelDirect();
          startDirect(e.clientX, host, kind);
          endDirect();
        }
        return;
      }

      if (
        type === "pointerup" ||
        type === "mouseup" ||
        type === "pointercancel"
      ) {
        if (direct && direct.host === host && direct.kind === kind) {
          endDirect();
        }
        return;
      }
      return;
    }

    if (type === "pointerdown" || type === "mousedown") {
      if (!session) start(e, "mouse");
      return;
    }
    if (type === "pointermove" || type === "mousemove") {
      if (session && session.source === "mouse") move(e);
      return;
    }
    if (
      type === "pointerup" ||
      type === "mouseup" ||
      type === "pointercancel"
    ) {
      if (session && session.source === "mouse") end(e);
    }
  };

  const nativeTypes = [
    "pointerdown",
    "pointermove",
    "pointerup",
    "pointercancel",
    "mousedown",
    "mousemove",
    "mouseup",
    "click",
    "dblclick",
    "contextmenu",
  ];
  for (const type of nativeTypes) {
    addEventListener(type, onNative, { capture: true, passive: false });
  }
})();
