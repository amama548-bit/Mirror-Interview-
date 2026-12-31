const $ = (id) => document.getElementById(id);
const save = (t) => localStorage.setItem("session", JSON.stringify(t));
const session = () => JSON.parse(localStorage.getItem("session") || "null");
const clear = () => localStorage.removeItem("session");

function say(text, error = false) {
  $("msg").textContent = text;
  $("msg").className = error ? "error" : "";
}

async function api(path, method = "GET", body, retry = true) {
  const headers = { "Content-Type": "application/json" };
  if (session()) headers.Authorization = "Bearer " + session().access_token;
  const res = await fetch(path, { method, headers, body: body && JSON.stringify(body) });
  // Token purana ho gaya ho to ek dafa refresh karo
  if (res.status === 401 && retry && session() && path !== "/api/login") {
    const r = await fetch("/api/refresh", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ refresh_token: session().refresh_token }),
    });
    if (r.ok) { save(await r.json()); return api(path, method, body, false); }
    clear();
  }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.detail || "Something went wrong. Try again.");
  return data;
}

async function busy(button, task) {
  button.disabled = true;
  say("Loading...");
  try { await task(); }
  catch (e) { say(e.message, true); }
  finally { button.disabled = false; }
}
