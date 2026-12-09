#!/usr/bin/env bash
# Build Kosika for phones: the engine, the programs it runs, and the
# on-phone model library, all into app/engine/ and app/programs.json.
#
#   KOSIKA=../kosika DESIGNS=../kosika-designs AGENTS=../kosika-agents/agents app/build.sh
#
# KOSIKA, DESIGNS and AGENTS are checkouts of the kosika, kosika-designs and
# kosika-agents repos (by default, next to this repo). Until the agents have
# left kosika, AGENTS falls back to kosika's own examples/agents.
# Needs Go and npm. The website's Pages
# workflow runs this on every push, so nothing built is kept in git.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
KOSIKA="$(cd "${KOSIKA:-$here/../../kosika}" && pwd)"
DESIGNS="$(cd "${DESIGNS:-$here/../../kosika-designs}" && pwd)"
AGENTS="${AGENTS:-$here/../../kosika-agents/agents}"
[ -d "$AGENTS" ] || AGENTS="$KOSIKA/examples/agents"
AGENTS="$(cd "$AGENTS" && pwd)"
mkdir -p "$here/engine"

# Kosi's face (the living white-line cell) comes from Kosika Designs when it has one; app/kosi-cell.js is the copy kept in git.
[ -f "$DESIGNS/kosi/kosi-cell.js" ] && cp "$DESIGNS/kosi/kosi-cell.js" "$here/kosi-cell.js"

echo "1/5  the Kosika engine, as WebAssembly"
(cd "$KOSIKA/native" && GOOS=js GOARCH=wasm go build -trimpath -ldflags="-s -w" -o "$here/engine/kosika.wasm" .)
cp "$(go env GOROOT)/lib/wasm/wasm_exec.js" "$here/engine/wasm_exec.js" 2>/dev/null ||
  cp "$(go env GOROOT)/misc/wasm/wasm_exec.js" "$here/engine/wasm_exec.js"

echo "2/5  the model that runs on the phone (WebLLM)"
WEBLLM_VERSION=0.2.88
if [ ! -f "$here/engine/web-llm.js" ] || ! grep -q "$WEBLLM_VERSION" "$here/engine/web-llm.version" 2>/dev/null; then
  tmp="$(mktemp -d)"
  (cd "$tmp" && npm pack --silent "@mlc-ai/web-llm@$WEBLLM_VERSION" >/dev/null && tar xzf ./*.tgz)
  cp "$tmp/package/lib/index.js" "$here/engine/web-llm.js"
  echo "$WEBLLM_VERSION" > "$here/engine/web-llm.version"
  rm -rf "$tmp"
fi

echo "3/5  the programs: Kosi, the agents and the Explainer"
KOSIKA_DIR="$KOSIKA" node - "$here" "$AGENTS" "$DESIGNS" <<'EOF'
const fs = require("fs"), path = require("path");
const [here, agents, designs] = process.argv.slice(2);
const kos = (dir) => Object.fromEntries(fs.readdirSync(dir).filter((f) => f.endsWith(".kos")).map((f) => [f, fs.readFileSync(path.join(dir, f), "utf8")]));
const programs = {
  kosi: { main: "kosi.kos", files: kos(path.join(here, "kosi")), memory: true },
  explain: { main: "explain.kos", files: { "explain.kos": fs.readFileSync(path.join(designs, "explain.kos"), "utf8") } },
};
for (const name of ["study", "coach", "notebook", "router", "ai"]) {
  // Kosika AI is new: a checkout of kosika-agents without it builds without it.
  if (name === "ai" && !fs.existsSync(path.join(agents, name))) continue;
  programs[name] = { main: "main.kos", files: kos(path.join(agents, name)), memory: true };
  // Kosika AI reads formulas and draws curves in Kosika itself: many small steps.
  if (name === "ai") programs[name].maxCalls = 400000;
}
// Kosi's orb page (app/orb.html): the front door's own programs from kosika,
// one entry per tool, run in this app's engine instead of Studio's server.
const front = path.join(process.env.KOSIKA_DIR, "examples", "front_door");
if (fs.existsSync(path.join(front, "front_door.kos"))) {
  const files = kos(front);
  delete files["kosi_orb.kos"]; // the orb's body is computed by the page itself
  for (const [name, main] of [["door", "front_door.kos"], ["door_designs", "front_designs.kos"], ["door_code", "front_code.kos"], ["door_caps", "front_caps.kos"]]) {
    programs[name] = { main, files, memory: name === "door", maxCalls: 1000000 };
  }
}
// A program that declares no model is run without one: the engine refuses
// a model it was given but has no use for.
for (const p of Object.values(programs)) p.models = Object.values(p.files).some((t) => /^model\s|^import "std\/designs/m.test(t));
fs.writeFileSync(path.join(here, "programs.json"), JSON.stringify(programs));
console.log("     " + Object.keys(programs).join(", "));
EOF

# Kosi's orb page, from kosika's front door: the in-page engine is the app's own,
# and app/orb-shim.js answers what Studio's server answers on the laptop.
if [ -f "$KOSIKA/examples/front_door/kosi_kosika.html" ]; then
  node - "$KOSIKA/examples/front_door/kosi_kosika.html" "$here/orb.html" <<'EOF'
const fs = require("fs");
const [from, to] = process.argv.slice(2);
let html = fs.readFileSync(from, "utf8");
const runner = '<script src="/wasm_exec.js"></script>';
if (!html.includes(runner)) { console.error("kosi_kosika.html no longer loads /wasm_exec.js: update build.sh"); process.exit(1); }
html = html.replace(runner, '<script src="engine/wasm_exec.js"></script>\n<script src="orb-shim.js"></script>');
html = html.replace("</title>", '</title>\n<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">');
const at = html.lastIndexOf("</body>");
const back = '<a href="./" style="position:fixed;left:14px;bottom:14px;z-index:60;font:12px system-ui,sans-serif;letter-spacing:.08em;text-transform:uppercase;color:rgba(255,255,255,.7);border:1px solid rgba(255,255,255,.25);border-radius:999px;padding:8px 12px;text-decoration:none">Kosika app</a>\n';
html = at >= 0 ? html.slice(0, at) + back + html.slice(at) : html + back;
fs.writeFileSync(to, html);
console.log("     orb.html from kosi_kosika.html");
EOF
fi

echo "4/5  the app's look, made by Kosika Designs (look.kos)"
tmpbin="$(mktemp -d)"
(cd "$KOSIKA/native" && go build -o "$tmpbin/kosika-native" .)
echo '{"ask": {"seed": 137}}' > "$tmpbin/in.json"
"$tmpbin/kosika-native" run "$here/kosi/look.kos" --workflow look --input "$tmpbin/in.json" --json --trace "$tmpbin/trace.jsonl" > "$here/look.json"
node -e 'const l=require(process.argv[1]); if (l.problems.length) { console.error(l.problems.join("\n")); process.exit(1) } require("fs").writeFileSync(process.argv[2], "/* Made by Kosika Designs (app/kosi/look.kos): its palettes and the motion of its art. */\n" + l.css)' "$here/look.json" "$here/look.css"
rm -rf "$tmpbin"

echo "5/5  the build's name, so phones fetch the new one"
id="$(cat "$here/engine/kosika.wasm" "$here/programs.json" "$here/look.json" "$here"/*.js "$here"/*.html "$here"/*.css | sha256sum | cut -c1-12)"
echo "self.KOSIKA_BUILD = \"$id\";" > "$here/build-id.js"
ls -la "$here/engine" | sed 's/^/     /'
echo "built $id"
