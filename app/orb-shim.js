// Kosi's orb page from Kosika Studio (kosika: examples/front_door/kosi_kosika.html),
// fitted for the phone, where there is no Studio server. build.sh copies the
// page to app/orb.html and puts this file before the page's own scripts.
//
// What it changes: the page asks its server for /ask, /kosika.wasm and
// /kosi.json. Here /kosika.wasm is the app's engine (engine/kosika.wasm), and
// /ask runs the same Kosika programs the server runs (front_door.kos and its
// tools) in the app's engine worker, on the phone. Research needs Studio on the
// laptop and the open web, so it is shown as not connected here.
"use strict";
(function () {
  const realFetch = window.fetch.bind(window);
  const json = (value) => new Response(JSON.stringify(value), { headers: { "Content-Type": "application/json" } });
  let kosika = null;
  const engine = () => (kosika ||= import("./kosika.js"));

  async function runKos(program, workflow, input) {
    const k = await engine();
    const done = await k.run(program, workflow, input);
    if (done.code === 0 && done.result && typeof done.result === "object") return { value: done.result, ms: done.ms };
    return { value: { error: (done.stderr || "Kosika gave no answer").slice(-300) }, ms: done.ms };
  }

  async function ask(text) {
    const steps = [];
    const plan = await runKos("door", "front_plan", { ask: { text } });
    if (plan.value.error) return { error: plan.value.error };
    const p = plan.value;
    steps.push({ label: "front_plan (front_door.kos), on this phone: asked the Brain, split the ask, picked tools (" + (p.why || "") + ")", ms: plan.ms, bars: [0, 0, 0] });
    const tools = (p.tools && p.tools.length ? p.tools : ["Research"]).slice(0, 3);
    p.on = tools.map((t) => t !== "Research");
    const answer = { plan: p, tool: tools[0] };
    for (const tool of tools) {
      if (tool === "Designs") {
        const d = await runKos("door_designs", "front_design", { d: { text } });
        answer.design = d.value;
        steps.push({ label: "front_designs.kos placed every point of the " + (d.value.name || "?") + " pattern", ms: d.ms, graph: "Designs" });
      } else if (tool === "Code helper") {
        const c = await runKos("door_code", "front_code", { c: { text } });
        answer.code = c.value;
        steps.push({ label: "front_code.kos assembled the " + (c.value.name || "?") + " program", ms: c.ms, graph: "Code helper" });
      } else if (tool === "Capabilities") {
        const c = await runKos("door_caps", "front_caps", { c: { text } });
        answer.caps = c.value;
        steps.push({ label: "front_caps.kos read the capability catalog (" + (c.value.on_count ?? "?") + " of " + (c.value.total ?? "?") + " connected)", ms: c.ms, graph: "Capabilities" });
      } else {
        answer.research = { error: "Research is not connected on the phone: it runs in Studio on the laptop" };
      }
    }
    answer.steps = steps;
    return answer;
  }

  window.fetch = function (input, init) {
    const url = typeof input === "string" ? input : input && input.url;
    if (typeof url === "string") {
      if (url === "/kosika.wasm") return realFetch("engine/kosika.wasm", init);
      if (url.startsWith("/ask?q=")) {
        const q = decodeURIComponent(url.slice(7));
        return ask(q).then(json, (e) => json({ error: String(e) }));
      }
      if (url === "/kosi.json") return Promise.resolve(json({ error: "the in-page engine did not start on this phone" }));
    }
    return realFetch(input, init);
  };
})();
