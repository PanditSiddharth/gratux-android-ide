/**
 * UI for assets/adev.sh. All real work is in that script, so it can also be run by hand.
 * Actions run in a visible terminal; the component list is read through a hidden one.
 */
import { commands, fs, permissions, terminal, window, workspace } from "@gratux/sdk";
import type { ExtensionContext, Terminal, WebviewView, WebviewViewProvider } from "@gratux/sdk";

const VIEW_ID = "androidDev";
const q = (value: string) => `'${value.replace(/'/g, `'\\''`)}'`;
const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

let script = "";
// The tools run on this device even when an SSH folder is open.
const home = () => script.slice(0, Math.max(script.indexOf("/files/") + 7, 0)) + "home";
let hidden: Terminal | undefined;
let shown: Terminal | undefined;
let sequence = 0;

async function readList(): Promise<string[]> {
  if (!hidden) {
    hidden = terminal.createTerminal({ name: "android (status)", cwd: home(), showInPanel: false });
    hidden.onDidClose(() => (hidden = undefined));
  }
  // The list goes through a file: reading a hidden terminal's screen is not reliable.
  const out = `${workspace.rootPath}/.adev-list-${Date.now()}_${++sequence}`;
  await hidden.execute(`bash ${q(script)} list > ${q(out + ".tmp")}; mv ${q(out + ".tmp")} ${q(out)}`);
  for (let i = 0; i < 150; i++) {
    await sleep(200);
    const text = await fs.readFile(out).catch(() => "");
    if (text) {
      await hidden.execute(`rm -f ${q(out)}`);
      return text.trim().split("\n");
    }
  }
  throw new Error("could not read the tool list");
}

async function run(args: string[]): Promise<void> {
  if (!shown) {
    shown = terminal.createTerminal({ name: "Android", cwd: home(), showInPanel: true });
    shown.onDidClose(() => (shown = undefined));
  }
  await shown.show();
  await shown.execute(`bash ${q(script)} ${args.map(q).join(" ")}`);
}

const TYPES: Record<string, string> = {
  "Compose (Kotlin)": "compose",
  "Kotlin + XML": "views",
  "Java": "java",
  "Capacitor (web)": "capacitor",
  "React Native (Expo)": "react-native",
  "Flutter (needs SDK)": "flutter",
};

async function newProject(): Promise<void> {
  const form = await window.showForm({
    title: "New Android project",
    submitLabel: "Create",
    fields: [
      { id: "name", label: "App name (letters, numbers, - or _)", required: true },
      { id: "pkg", label: "Package name", placeHolder: "com.example.<name>" },
      { id: "type", label: "Type", type: "select", options: Object.keys(TYPES) },
    ],
  });
  if (!form) return;
  const name = String(form.name).trim();
  if (!/^[A-Za-z][A-Za-z0-9_-]*$/.test(name)) throw new Error("Start the name with a letter; use letters, numbers, - or _");
  const pkg = String(form.pkg).trim();
  await run(["new", `${home()}/${name}`, TYPES[String(form.type)] ?? "compose", ...(pkg ? [pkg] : [])]);
}

interface Message {
  type?: string;
  id?: string;
  project?: string;
  task?: string;
  host?: string;
  layout?: string;
}

async function handle(view: WebviewView, m: Message): Promise<void> {
  const project = (m.project ?? "").trim();
  const needProject = () => {
    if (!project) throw new Error("Enter the project folder first");
    return project;
  };
  switch (m.type) {
    case "ready":
    case "refresh":
      await view.webview.postMessage({ rows: await readList(), project: workspace.rootPath ?? "" });
      break;
    case "preview": {
      const layout = (m.layout ?? "").trim();
      if (!layout) throw new Error("Enter the layout XML file (full path, or relative to the project)");
      const path = layout.startsWith("/") ? layout : `${needProject()}/${layout}`;
      // Plain string values from the default strings.xml, when it is there.
      const res = path.replace(/\/layout[^/]*\/[^/]+$/, "/values/strings.xml");
      const strings = res === path ? "" : await fs.readFile(res).catch(() => "");
      await view.webview.postMessage({ xml: await fs.readFile(path), strings });
      break;
    }
    case "install":
      await run(["install", m.id ?? ""]);
      break;
    case "installCore":
      await run(["install-core"]);
      break;
    case "remove": {
      const answer = await window.showWarningMessage(`Remove ${m.id}?`, "Remove");
      if (answer === "Remove") await run(["remove", m.id ?? ""]);
      break;
    }
    case "newProject":
      await newProject();
      break;
    case "build":
      await run(["build", needProject(), (m.task ?? "").trim() || "assembleDebug"]);
      break;
    case "installApk":
      await run(["install-apk", needProject()]);
      break;
    case "backup":
    case "restore":
      await run([m.type]);
      break;
    case "export":
      await run(["export", needProject()]);
      break;
    case "remote":
      if (!m.host?.trim()) throw new Error("Enter user@host first");
      await run(["remote", m.host.trim(), needProject(), (m.task ?? "").trim() || "assembleDebug"]);
      break;
  }
}

const PAGE = `<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
<style>
body{font:13px system-ui;color:#ddd;background:#1e1e1e;margin:8px}
input{width:100%;box-sizing:border-box;margin:3px 0;padding:8px;background:#2a2a2a;color:#eee;border:1px solid #444;border-radius:4px}
button{margin:3px 3px 3px 0;padding:7px 10px;background:#0e639c;color:#fff;border:0;border-radius:4px}
#phone{background:#fff;color:#111;margin-top:6px;border-radius:8px;overflow:auto;max-height:480px}
#phone:empty{display:none}#phone div{box-sizing:border-box;min-height:18px}
.row{border-bottom:1px solid #333;padding:6px 0}.dim{color:#999;font-size:11px;word-break:break-all}
h3{margin:14px 0 4px;font-size:13px}#error{color:#f48771}
</style>
<div id="error"></div>
<h3>Project</h3>
<input id="project" placeholder="Project folder (full path)">
<input id="task" placeholder="Gradle task (assembleDebug)">
<button data-a="build">Build</button><button data-a="installApk">Install APK</button><button data-a="export">APK to Downloads</button>
<button data-a="newProject">New project…</button>
<input id="host" placeholder="Remote build: user@host"><button data-a="remote">Build on remote</button>
<h3>Layout preview (approximate)</h3>
<input id="layout" placeholder="app/src/main/res/layout/activity_main.xml">
<button data-a="preview">Preview XML</button>
<div class="dim">Common views and text only. Themes, drawables, ConstraintLayout positions and Compose are not rendered.</div>
<div id="phone"></div>
<h3>Tools <span class="dim" id="free"></span></h3>
<button data-a="installCore">Install all required</button><button data-a="refresh">Refresh</button>
<button data-a="backup">Backup tools</button><button data-a="restore">Restore backup</button>
<div class="dim">Saved as Downloads/gratux-android-tools.tar, which stays after uninstalling Gratux.</div>
<div id="tools">Loading...</div>
<script>
const $ = (id) => document.getElementById(id);
let api, announced = false;
const bridge = () => api || (typeof acquireGratuxApi === "function" ? (api = acquireGratuxApi()) : null);
const send = (type, id) => { $("error").textContent = ""; if (!bridge()) return false; api.postMessage({type, id, project: $("project").value, task: $("task").value, host: $("host").value, layout: $("layout").value}); return true; };
document.addEventListener("click", (e) => { const d = e.target.dataset; if (d.a) send(d.a, d.id); });
const el = (tag, text, cls) => { const n = document.createElement(tag); n.textContent = text; if (cls) n.className = cls; return n; };
// Builds DOM nodes with textContent only: nothing from the XML is treated as HTML.
function render(xml, strings) {
  const parse = (text) => new DOMParser().parseFromString(text, "text/xml");
  const values = {};
  if (strings) for (const s of parse(strings).querySelectorAll("string")) values[s.getAttribute("name")] = s.textContent;
  const doc = parse(xml);
  if (doc.querySelector("parsererror")) throw new Error("The XML has a syntax error");
  const px = (v) => v && /^-?[0-9.]+(dp|sp|px|dip)$/.test(v) ? parseFloat(v) + "px" : "";
  const text = (v) => v && v.startsWith("@string/") ? (values[v.slice(8)] ?? v) : (v || "");
  const color = (v) => v && /^#([0-9a-f]{6}|[0-9a-f]{3})$/i.test(v) ? v : v && /^#[0-9a-f]{8}$/i.test(v) ? "#" + v.slice(3) + v.slice(1, 3) : "";
  const node = (x) => {
    const get = (name) => x.getAttribute("android:" + name);
    const tag = x.tagName.split(".").pop(), n = document.createElement("div"), st = n.style;
    for (const side of ["width", "height"]) {
      const v = get("layout_" + side);
      if (v === "match_parent" || v === "fill_parent") st[side] = side === "width" ? "100%" : "auto"; else if (px(v)) st[side] = px(v);
    }
    if (get("layout_width") === "wrap_content") st.width = "fit-content";
    st.padding = px(get("padding")); st.margin = px(get("layout_margin"));
    for (const [a, c] of [["Top","Top"],["Bottom","Bottom"],["Start","Left"],["End","Right"],["Left","Left"],["Right","Right"]]) {
      if (px(get("padding" + a))) st["padding" + c] = px(get("padding" + a));
      if (px(get("layout_margin" + a))) st["margin" + c] = px(get("layout_margin" + a));
    }
    if (Number(get("layout_weight")) > 0) st.flex = get("layout_weight");
    if (color(get("background"))) st.background = color(get("background"));
    if (color(get("textColor"))) st.color = color(get("textColor"));
    if (px(get("textSize"))) st.fontSize = px(get("textSize"));
    if ((get("textStyle") || "").includes("bold")) st.fontWeight = "bold";
    const g = get("gravity") || "";
    if (g.includes("center")) st.textAlign = "center";
    if (get("visibility") === "gone") st.display = "none";
    if (get("visibility") === "invisible") st.visibility = "hidden";
    if (tag === "LinearLayout") {
      st.display = st.display || "flex";
      st.flexDirection = get("orientation") === "vertical" ? "column" : "row";
      if (g === "center" || g.includes("center_horizontal")) st[st.flexDirection === "column" ? "alignItems" : "justifyContent"] = "center";
    }
    if (tag === "TextView") n.textContent = text(get("text"));
    else if (tag.endsWith("Button")) { n.textContent = text(get("text")); Object.assign(st, { background: st.background || "#6750a4", color: st.color || "#fff", padding: st.padding || "8px 16px", borderRadius: "18px", textAlign: "center" }); }
    else if (tag === "EditText" || tag === "TextInputEditText") { n.textContent = text(get("text") || get("hint")); st.borderBottom = "1px solid #777"; if (!get("text")) st.color = "#888"; }
    else if (tag === "ImageView") { n.textContent = "image"; Object.assign(st, { background: "#ddd", minWidth: "48px", minHeight: "48px", textAlign: "center" }); }
    else if (!x.children.length) { n.textContent = "[" + tag + "]"; st.border = "1px dashed #999"; }
    for (const child of x.children) n.append(node(child));
    return n;
  };
  $("phone").textContent = "";
  $("phone").append(node(doc.documentElement));
}
window.addEventListener("message", ({data}) => {
  if (data.xml !== undefined) { try { render(data.xml, data.strings); } catch (e) { $("error").textContent = e.message; } return; }
  if (data.error) { $("error").textContent = data.error; return; }
  $("error").textContent = "";
  if (!$("project").value) $("project").value = data.project;
  $("tools").textContent = "";
  for (const line of data.rows) {
    const [id, kind, state, title, size, source] = line.split("|");
    if (id === "free") { $("free").textContent = kind + " MB free"; continue; }
    const row = el("div", "", "row");
    row.append(el("div", title + (kind === "optional" ? " (optional)" : "")));
    row.append(el("div", state + " · " + size, "dim"), el("div", source, "dim"));
    const action = state === "missing" ? (id === "cache" ? "" : "install") : state === "installed" ? "remove" : "";
    if (action) { const b = el("button", action); b.dataset.a = action; b.dataset.id = id; row.append(b); }
    $("tools").append(row);
  }
});
// Gratux injects the bridge after the page loads, so announce until it exists.
const announce = () => { if (!announced && send("ready")) announced = true; };
window.__gratuxOnLoad = announce;
for (const delay of [0, 300, 1500]) setTimeout(announce, delay);
</script>`;

export async function activate(context: ExtensionContext): Promise<void> {
  script = context.asAbsolutePath("assets/adev.sh");
  const provider: WebviewViewProvider = {
    resolveWebviewView(view) {
      view.webview.onDidReceiveMessage(async (raw: unknown) => {
        try {
          for (const name of ["terminal.execute", "terminal.read"]) {
            if (!permissions.check(name) && !(await permissions.request(name))) throw new Error(`Allow the ${name} permission`);
          }
          await handle(view, (raw ?? {}) as Message);
        } catch (error) {
          await view.webview.postMessage({ error: error instanceof Error ? error.message : String(error) });
        }
      });
      view.webview.html = PAGE;
    },
  };
  context.subscriptions.push(
    window.registerWebviewViewProvider(VIEW_ID, provider),
    commands.registerCommand("androidDev.open", () => window.showView(VIEW_ID)),
    commands.registerCommand("androidDev.newProject", () =>
      newProject().catch((error) => window.showErrorMessage(error instanceof Error ? error.message : String(error))),
    ),
  );
}
