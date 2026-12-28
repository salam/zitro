// Joins a MATI board for the app. Bundled into Resources/mati.js by web/build.sh.
import * as Y from "yjs";
import { WebsocketProvider } from "y-websocket";

const say = (m) => window.webkit.messageHandlers.egg.postMessage(JSON.stringify(m));
let doc, link, sig, me, peers = [], ping, timer, copyTimer, gone, synced = false, refused = false;
const sent = new Map();                                            // pictures the app already has
const soon = () => { clearTimeout(timer); timer = setTimeout(send, 250); if (!copyTimer) copyTimer = setTimeout(copy, 3000); };
const windows = () => doc.getMap("windows"), lane = () => doc.getText("clipboardLane");
const top = () => [...windows().values()].reduce((a, n) => Math.max(a, n.z || 0), 0) + 1;
function send() {
  const items = [...windows().entries()].filter(([, n]) => n && typeof n === "object").map(([id, n]) => {
    const image = n.imageData || "", fresh = sent.get(id) !== image; sent.set(id, image);
    return { id, type: n.type, x: n.x, y: n.y, w: n.w, h: n.h, z: n.z || 0, title: n.title || "", body: n.body || "", url: n.url || "", image: fresh ? image : "", color: n.color || "", by: n.participantId || "" };
  });
  for (const id of sent.keys()) if (!windows().has(id)) sent.delete(id);
  const cursors = [...link.awareness.getStates().entries()].filter(([id, s]) => id !== doc.clientID && s.cursor && s.user).map(([, s]) => ({ x: s.cursor.x, y: s.cursor.y, name: s.user.name || "", color: s.user.color || "" }));
  const files = [...doc.getMap("scratchpadFiles").entries()].map(([id, f]) => ({ id, name: String(f?.name || ""), size: f?.size || 0 }));
  say({ t: "board", items, cursors, files, lane: lane().toString(), me: me?.participantId || "", peers: peers.map((p) => ({ id: p.id, name: p.displayName, role: p.role, color: p.color })) });
}
// The server forgets a board as soon as nobody has it open, so the app keeps a copy of the notes.
function copy() {
  copyTimer = null; if (!synced) return;
  const notes = [...windows().values()].filter((n) => n?.type === "postit"), text = lane().toString();
  if (notes.length || text) say({ t: "copy", n: notes.length, data: JSON.stringify({ notes, lane: text }) });
}
window.mati = {
  async go(origin, code, name, password) {
    const ws = origin.replace(/^http/, "ws"); let access = "";
    if (password) {
      const r = await fetch(`${origin}/api/rooms/${code}/verify-access`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ password }) }).catch(() => null), j = r ? await r.json().catch(() => ({})) : {};
      if (!j.token) { say({ t: "error", v: j.code || j.error || "OFFLINE" }); return; }
      access = j.token;
    }
    doc = new Y.Doc();
    link = new WebsocketProvider(`${ws}/ws/yjs`, code, doc, access ? { params: { access } } : {});
    link.on("status", (s) => { if (!refused) say({ t: "status", v: s.status }); });
    link.on("sync", (ok) => { if (!ok) return; if (!synced) { const fresh = doc.store.clients.size === 0; synced = true; say({ t: "synced", fresh, access }); } soon(); });
    windows().observeDeep(soon); lane().observe(soon); doc.getMap("scratchpadFiles").observe(soon);
    link.awareness.on("change", soon);
    const join = () => {
      sig = new WebSocket(`${ws}/ws/signaling`);
      sig.onopen = () => { sig.send(JSON.stringify({ type: "join", room: code, displayName: name, role: "contributor", ...(access ? { boardAccessToken: access } : {}) })); clearInterval(ping); ping = setInterval(() => sig.readyState === 1 && sig.send('{"type":"ping"}'), 20000); };
      sig.onclose = () => setTimeout(join, 3000);
      sig.onmessage = (e) => {
        let m; try { m = JSON.parse(e.data); } catch { return; }
        if (m.type === "error" || m.type === "join-denied") { refused = true; sig.onclose = null; link.disconnect(); say({ t: "error", v: m.code || "JOIN_FAILED" }); }
        else if (m.type === "joined") { me = m; peers = m.peers || []; link.awareness.setLocalStateField("user", { id: m.participantId, name, color: m.color }); say({ t: "joined" }); soon(); }
        else if (m.type === "peer-joined") { peers = peers.filter((p) => p.id !== m.peer.id).concat(m.peer); soon(); }
        else if (m.type === "peer-left") { peers = peers.filter((p) => p.id !== m.peerId); soon(); }
        else if (m.type === "agent-frame") say({ t: "frame", id: m.windowId, data: m.data });
      };
    };
    join();
  },
  note(id, body, x, y, color, image, side) {
    const pic = image ? { imageData: image, imageAlt: "Skizze", imageWidth: side, imageHeight: side } : {};
    windows().set(id, { id, type: "postit", participantId: me?.participantId || "", x, y, w: image ? 320 : 240, h: image ? (body ? 400 : 340) : 180, z: top(), body, color: color || "#fff8b0", ...pic });
    return true;
  },
  // Always starts from the newest state, so that only the changed fields can overwrite someone else's.
  edit(id, patch) { const n = windows().get(id); if (!n) return false; windows().set(id, { ...n, ...patch }); return true; },
  remove(id) { const n = windows().get(id); if (!n) return false; gone = n; windows().delete(id); return true; },
  undo() { if (!gone) return false; windows().set(gone.id, gone); gone = null; return true; },
  write(text) { const l = lane(), t = (l.length ? "\n" : "") + text; if (l.length + t.length > 32768) return false; l.insert(l.length, t); return true; },
  restore(data) {
    const c = JSON.parse(data);
    doc.transact(() => { for (const n of c.notes || []) if (n?.id && !windows().has(n.id)) windows().set(n.id, n); const t = lane().toString(); if (c.lane && !t.includes(c.lane)) lane().insert(0, (c.lane + (t ? "\n" : "")).slice(0, 32768 - t.length)); });
    return true;
  },
};
say({ t: "ready" });
