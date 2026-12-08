const root = document.querySelector("[data-demo]");

const modules = {
  smartScan: {
    name: "Smart Scan",
    palette: ["008a5e", "00261b", "6ff5c1", "00c088", "007cb0"],
    subtitle: "One pass to check your Mac. Nothing is removed without your approval.",
    features: ["Junk files and duplicates", "Slowdowns and updates", "Security check"],
  },
  cleanup: {
    name: "Cleanup", title: "Remove unnecessary files",
    palette: ["0084a3", "002533", "7cebff", "00afd6", "2e5be0"],
    subtitle: "Make room by clearing files your Mac and apps can recreate.",
    summary: ["4.26 GB", "Ready to review"],
    action: "Clean",
    groups: [
      ["System Junk", ["System and app caches", "2.84 GB · Sample caches"], ["System logs", "640 MB · Sample log files"]],
      ["AI Junk", ["Model download cache", "530 MB · Sample development files"]],
      ["Mail Attachments", ["Archived message attachments", "189 MB · Sample attachments"]],
      ["Trash Bins", ["Sample Trash", "61 MB · 12 items"]],
    ],
  },
  protection: {
    name: "Protection",
    palette: ["6424c4", "190542", "d0b2ff", "9a40ff", "c42a9c"],
    subtitle: "Check for malware and review privacy, permissions, and macOS security.",
    summary: ["Nothing found", "288 sample files checked"],
    actions: {1: "Clear"},
    groups: [
      ["Malware", ["ClamAV", "No known threats in 288 sample files"], ["Signatures", "Sample database is up to date"]],
      ["Privacy", ["Safari browsing data", "248 sample entries"], ["Chrome cookies", "56 sample entries"]],
      ["App Permissions", ["Notes", "Files and folders"], ["Camera Studio", "Camera and microphone"]],
      ["Startup Items", ["Sample sync helper", "Enabled at login"]],
      ["macOS Security", ["FileVault", "On"], ["Gatekeeper", "On"], ["Firewall", "On"]],
    ],
  },
  performance: {
    name: "Performance",
    palette: ["c45400", "401200", "ffd08a", "ff8a00", "d42a1e"],
    subtitle: "See what’s slowing down your Mac and review maintenance tasks.",
    summary: ["All clear", "30 seconds of sample measurements"],
    actions: {0: "Run", 1: "Disable", 2: "Disable"},
    groups: [
      ["Maintenance Tasks", ["Rebuild Spotlight index", "Maintenance task"], ["Flush DNS cache", "Maintenance task"]],
      ["Login Items", ["Sample Sync", "Starts at login"], ["Studio Launcher", "Starts at login"]],
      ["Background Items", ["Backup helper", "Runs in the background"]],
      ["Diagnostics", ["CPU activity", "18% · Sample reading"], ["Memory pressure", "Normal · Sample reading"]],
    ],
  },
  applications: {
    name: "Applications",
    palette: ["0f4fe0", "02124c", "a3caff", "1f7bff", "6e2ae0"],
    subtitle: "Uninstall apps, review available updates, and clear files left behind.",
    summary: ["2 updates", "12 sample apps"], action: "Apply",
    groups: [
      ["Uninstaller", ["Photo Desk", "420 MB · Sample app"], ["Sketch Journal", "167 MB · Sample app"]],
      ["App Updates", ["Studio Notes", "1.4 → 1.5"], ["Sample Browser", "3.2 → 3.3"]],
      ["Leftovers", ["Old Studio cache", "186 MB · Sample leftover"]],
      ["Extensions", ["Sample Share Extension", "Enabled"]],
    ],
  },
  myFiles: {
    name: "My Files",
    palette: ["cc2e48", "42041c", "ffc4bb", "ff4f57", "e8701e"],
    subtitle: "Find large files, duplicates, similar photos, and old downloads.",
    summary: ["19.1 MB", "Duplicates in Downloads"], action: "Move to Trash",
    groups: [
      ["Large Files", ["Sample montage.mov", "4.6 GB · Movies"], ["Studio export.zip", "1.1 GB · Downloads"]],
      ["Duplicates", ["Sample report copy.pdf", "12.4 MB · Downloads"], ["Sample photo copy.jpg", "6.7 MB · Downloads"]],
      ["Similar Photos", ["Sample portrait copy.jpg", "3.1 MB · Pictures"]],
      ["Downloads", ["Example archive.zip", "1.1 GB · Downloads"]],
    ],
  },
  storageMap: {
    name: "Storage Map",
    palette: ["3f38c4", "0d0842", "bbc1ff", "655cff", "9a2ad4"],
    subtitle: "See which files and folders take up space on your Mac.",
    groups: [
      ["Applications", ["Sample photo editor", "14.3 GB"], ["Sample tools", "9.6 GB"]],
      ["Documents", ["Studio projects", "31.6 GB"], ["Archive", "7.4 GB"]],
      ["Media", ["Movies", "34.2 GB"], ["Pictures", "18.4 GB"]],
      ["System Data", ["Sample system data", "26.0 GB"]],
    ],
  },
  cloud: {
    name: "Cloud Cleanup",
    palette: ["0074cc", "001f46", "aee3ff", "0a9cff", "00aca0"],
    subtitle: "Review downloaded copies of cloud files and free up local space.",
    action: "Free up space",
    groups: [
      ["iCloud Drive", ["Studio Archive", "3.6 GB · Downloaded copy"], ["Sample exports", "2.1 GB · Downloaded copy"]],
      ["Dropbox", ["Shared project archive", "1.4 GB · Downloaded copy"]],
      ["OneDrive", ["Sample assets", "860 MB · Downloaded copy"]],
    ],
  },
  tools: { name: "My Tools", palette: ["8a2199", "270536", "f4baff", "cf3be6", "d6286a"] },
  activity: { name: "My Activity", palette: ["007a80", "00262e", "b4f5d2", "00b8a9", "2e9e48"] },
};

const keys = Object.keys(modules);
const smartResults = ["cleanup", "protection", "performance", "applications", "myFiles"];
const sampleTools = ["Screen Cleaning", "Ad Blocker", "Broken Preferences", "Deleted Accounts", "Password Generator", "AI Junk", "App Permissions", "Trash Bins"];
const storageWidths = [28, 25, 32, 15];
const state = {
  section: "smartScan", compact: false, detail: null, scan: null, confirm: null, smartDone: false, reviewFromSmart: false,
  results: new Map(), changed: new Set(), selected: new Set(),
  smartChoices: new Set(["cleanup"]), activityFilter: "All",
  history: [{ title: "Smart Scan completed", detail: "Sample activity", kind: "Scans" }],
};

const scene = root.querySelector("[data-demo-main]");
const navigation = root.querySelector("[data-modules]");
const frame = root.querySelector(".demo-frame");
const notice = root.querySelector("[data-status]");
const dialog = root.querySelector("dialog");
const action = root.querySelector("[data-demo-action]");
const actionButton = action.querySelector("button");
const ring = action.querySelector(".demo-ring");
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
const scanSteps = ["Finding junk files…", "Checking for threats…", "Measuring performance…", "Checking for app updates…", "Comparing duplicate files…"];
let outgoingPage;

function art(id) {
  return id === "smartScan" ? "site/mac-art.webp" : "site/demo/" + id + ".webp";
}

function glyph(id) {
  return '<span class="demo-glyph" style="--column:' + (keys.indexOf(id) * 100 / 9) + '%" aria-hidden="true"></span>';
}

function button(label, action, attrs = "", css = "demo-button") {
  return '<button type="button" class="' + css + '" data-action="' + action + '" ' + attrs + ">" + label + "</button>";
}

function renderNavigation() {
  navigation.innerHTML = keys.map((id) => button(
    glyph(id) + '<span class="demo-nav-label">' + modules[id].name + "</span>",
    "section", 'data-id="' + id + '" title="' + modules[id].name + '" aria-label="' + modules[id].name +
    '"' + (state.section === id ? ' aria-current="true"' : ""), "demo-nav-button"
  )).join("");
  const toggle = root.querySelector(".demo-collapse");
  const caption = state.compact ? "Expand sidebar" : "Collapse sidebar";
  toggle.setAttribute("aria-label", caption);
  toggle.title = caption;
}

function hero(id, scanning = false) {
  const section = modules[id];
  const features = section.features ?? section.groups.map(([title]) => title);
  const featureGlyphs = id === "smartScan" ? ["cleanup", "performance", "protection"] : [];
  const title = scanning ? "Analyzing…" : section.title ?? section.name;
  return '<div class="demo-stage"><img class="demo-art" alt="" src="' + art(id) + '">' +
    '<div class="demo-intro"><h3>' + title + '</h3><p>' + section.subtitle + "</p><ul>" +
    features.map((title, index) => "<li>" + glyph(featureGlyphs[index] ?? id) + title + "</li>").join("") +
    "</ul>" + (id === "smartScan" ? '<p class="demo-last">Last scan: Today at 9:42</p>' : "") + "</div></div>";
}

function setProgress(progress) {
  ring.style.setProperty("--scan-progress", progress);
  ring.setAttribute("aria-valuenow", progress);
}

function setAction(label, command, enabled = true, progress = null) {
  action.hidden = !label;
  actionButton.textContent = label;
  actionButton.dataset.action = command;
  actionButton.disabled = !enabled;
  ring.hidden = progress === null;
  if (progress !== null) setProgress(progress);
}

function resultHeader(label, back = '<span></span>') {
  return '<div class="demo-topbar">' + back + '<span>' + label + '</span><span></span></div>';
}

function smartTiles(scanning = false) {
  const partial = state.results.get("smartScan") === "partial";
  const rows = [smartResults.slice(0, 3), smartResults.slice(3)];
  return '<div class="demo-results demo-smart-results">' + resultHeader("Smart Scan", scanning ? "<span></span>" :
    button("↶ Start over", "restart", "", "demo-plain")) +
    (scanning ? "" : '<h3>' + (partial ? "Scan stopped — partial results" : "Here’s what we found") + "</h3>") +
    '<div class="demo-grid demo-smart-grid">' +
    rows.map((row) => '<div class="demo-smart-row">' + row.map((id) => {
      const item = modules[id];
      const selectable = !scanning && (id === "cleanup" || id === "myFiles");
      const step = scanSteps[smartResults.indexOf(id)];
      const result = '<strong>' + item.summary[0] + '</strong><div><span>' + item.summary[1] + "</span>" +
        (scanning ? "" : button("Review", "review", 'data-id="' + id + '" aria-label="Review ' + item.name + '"')) + "</div>";
      return '<article class="demo-tile" data-result="' + id + '" style="--tile-accent:#' + item.palette[3] + '"><img src="' + art(id) +
        '" alt=""><div class="demo-tile-label">' +
        (selectable ? '<label><input type="checkbox" data-choice="' + id + '"' +
          (state.smartChoices.has(id) ? " checked" : "") + "> " + item.name + "</label>" : item.name) +
        '</div><div class="demo-tile-detail">' + result + "</div>" +
        (scanning ? '<p class="demo-scan-step">' + step + "</p>" : "") + "</article>";
    }).join("") + "</div>").join("") + "</div></div>";
}

function updateSmartTiles(progress) {
  const featured = Math.min(4, Math.floor(progress / 20));
  scene.querySelectorAll("[data-result]").forEach((tile, index) => {
    tile.dataset.scanState = index === featured ? "current" : index < featured ? "done" : "pending";
  });
  scene.querySelectorAll(".demo-smart-row").forEach((row) => {
    const index = [...row.children].findIndex((tile) => tile.dataset.scanState === "current");
    row.dataset.featured = index < 0 ? "" : String(index + 1);
  });
}

function moduleResults(id) {
  const module = modules[id];
  const partial = state.results.get(id) === "partial";
  const groups = partial ? module.groups.slice(0, Math.ceil(module.groups.length / 2)) : module.groups;
  const banner = id === "storageMap" && !partial ?
    '<div class="demo-storage-bar" aria-label="Sample storage categories">' + groups.map(([title], index) =>
      button(title, "detail", 'data-index="' + index + '" style="--segment:' + storageWidths[index] + '%"', "demo-segment")
    ).join("") + "</div>" : "";
  const back = state.reviewFromSmart ? button("‹ Smart Scan", "back-smart", "", "demo-plain") :
    button("↶ Start over", "restart", "", "demo-plain");
  return '<div class="demo-results">' + resultHeader(module.name, back) +
    '<h3>' + (partial ? "Scan stopped — partial results" : id === "storageMap" ? "What’s using your storage" : "Here’s what we found") + "</h3>" + banner +
    '<div class="demo-grid">' + groups.map(([title, ...rows], group) => {
      const count = rows.filter((_, index) => !state.changed.has(itemKey(id, group, index))).length;
      return '<article class="demo-tile"><div class="demo-tile-label">' + glyph(id) + title +
        '</div><div class="demo-tile-detail"><strong>' + count + (count === 1 ? " item" : " items") + "</strong><div><span>" +
        (count === 0 ? "Reviewed" : "Sample results") + '</span>' + button("Review", "detail", 'data-index="' + group + '" aria-label="Review ' + title + '"') +
        "</div></div></article>";
    }).join("") + "</div></div>";
}

function itemKey(id, group, index) {
  return id + ":" + group + ":" + index;
}

function detailView(id) {
  const module = modules[id];
  const [title, ...rows] = module.groups[state.detail];
  const action = id === "applications" ? ["Uninstall", "Update", "Remove", "Disable"][state.detail] :
    module.actions?.[state.detail] ?? module.action;
  return '<div class="demo-manager">' + resultHeader(module.name + " Manager", button("‹ Back", "back", "", "demo-plain")) +
    '<div class="demo-manager-body"><nav aria-label="' + module.name + ' categories" class="demo-manager-nav">' +
    module.groups.map(([label], index) => button(label, "detail", 'data-index="' + index +
      '"' + (index === state.detail ? ' aria-current="true"' : ""), "demo-manager-tab")).join("") +
    '</nav><div class="demo-detail"><h3>' + title + '</h3><ul class="demo-rows">' +
    rows.map(([label, caption], index) => {
      const key = itemKey(id, state.detail, index);
      const changed = state.changed.has(key);
      const mark = action && !changed ? '<input type="checkbox" data-item="' + key + '" aria-label="Select ' +
        label + '"' + (state.selected.has(key) ? " checked" : "") + ">" : changed ? '<span class="demo-complete">Done</span>' : "";
      return '<li>' + glyph(id) + '<div><strong>' + label + '</strong><span>' + caption + "</span></div>" + mark + "</li>";
    }).join("") + "</ul>" + (action ? '<div class="demo-detail-actions">' +
      button(action, "confirm-items",
        state.selected.size ? "" : "disabled", "demo-button demo-primary") + "</div>" : "") + "</div></div></div>";
}

function toolsView() {
  return '<div class="demo-results">' + resultHeader("My Tools") + '<h3>My Tools</h3>' +
    '<p class="demo-explainer">Tools are shown for preview. They don’t run in the demo.</p><div class="demo-grid demo-tools">' +
    sampleTools.map((label) => button(glyph("tools") + "<span>" + label + "</span>", "tool", "", "demo-tool")).join("") +
    "</div></div>";
}

function activityView() {
  const filters = ["All", "Scans", "Changes"];
  const history = state.history.filter((event) => state.activityFilter === "All" || event.kind === state.activityFilter);
  return '<div class="demo-results">' + resultHeader("My Activity") + '<h3>My Activity</h3>' +
    '<div class="demo-filters" aria-label="Filter activity">' + filters.map((filter) => button(filter, "filter",
      'data-id="' + filter + '" aria-pressed="' + (state.activityFilter === filter) + '"')).join("") +
    '</div><ul class="demo-rows">' + (history.length ? history.map(({title, detail}) =>
      '<li>' + glyph("activity") + '<div><strong>' + title + '</strong><span>' + detail + "</span></div></li>"
    ).join("") : "<li>No activity for this filter.</li>") + "</ul></div>";
}

function present(view, direction = 0, cascade = false) {
  outgoingPage?.remove();
  if (direction && !reducedMotion.matches && scene.firstElementChild) {
    const pose = getComputedStyle(scene);
    const outgoing = scene.cloneNode(true);
    outgoing.classList.add("demo-outgoing");
    outgoing.removeAttribute("data-demo-main");
    outgoing.inert = true;
    outgoing.setAttribute("aria-hidden", "true");
    scene.after(outgoing);
    outgoingPage = outgoing;
    outgoing.animate([
      {transform: pose.transform, opacity: pose.opacity, filter: pose.filter},
      {transform: "translateY(" + (-24 * direction) + "px)", opacity: 0, filter: "blur(7px)"},
    ], {duration: 165, easing: "ease-out"}).finished.then(() => outgoing.remove());
  }
  scene.getAnimations().forEach((animation) => animation.cancel());
  scene.innerHTML = view;
  if (reducedMotion.matches) return;
  if (direction) {
    scene.animate([
      {transform: "translateY(" + (26 * direction) + "px)", opacity: 0, filter: "blur(7px)"},
      {transform: "translateY(0)", opacity: 1, filter: "blur(0)"},
    ], {duration: 315, easing: "cubic-bezier(.22,.75,.22,1)"});
  } else if (cascade) {
    scene.querySelectorAll(".demo-tile").forEach((tile, index) => {
      tile.animate([
        {transform: "translateY(13px) scale(.98)", opacity: 0},
        {transform: "translateY(0) scale(1)", opacity: 1},
      ], {duration: 280, delay: index * 38, fill: "backwards", easing: "cubic-bezier(.19,.8,.25,1)"});
    });
  }
}

function render({ direction = 0, cascade = false } = {}) {
  const { section, scan } = state;
  const module = modules[section];
  ["top", "bottom", "accent", "button", "glow"].forEach((name, index) => {
    frame.style.setProperty("--demo-" + name, "#" + module.palette[index]);
  });
  frame.classList.toggle("demo-compact", state.compact);
  renderNavigation();
  let view;
  let control = ["", ""];
  if (section === "tools") view = toolsView();
  else if (section === "activity") view = activityView();
  else if (scan?.id === section) {
    view = section === "smartScan" ? smartTiles(true) : hero(section, true);
    control = ["Stop", "stop", true, scan.progress];
  } else if (section === "smartScan" && state.smartDone) {
    view = '<div class="demo-results">' + resultHeader("Smart Scan") +
      '<h3>Done</h3><p class="demo-explainer">Your selected sample changes have been applied.</p></div>';
    control = ["Done", "restart"];
  } else if (state.detail !== null) view = detailView(section);
  else if (state.results.has(section)) {
    view = section === "smartScan" ? smartTiles() : moduleResults(section);
    if (section === "smartScan") control = ["Run", "confirm-smart", !!state.smartChoices.size];
  } else {
    view = hero(section);
    control = ["Scan", "scan"];
  }
  present(view, direction, cascade);
  setAction(...control);
  if (scan?.id === "smartScan" && section === scan.id) updateSmartTiles(scan.progress);
}

function finishScan(partial) {
  const scan = state.scan;
  clearInterval(scan.timer);
  state.results.set(scan.id, partial ? "partial" : "complete");
  state.history.unshift({title: modules[scan.id].name + (partial ? " stopped" : " completed"), detail: "Simulated scan · just now", kind: "Scans"});
  state.scan = null;
  notice.textContent = partial ? "Sample scan stopped." : "Sample scan complete.";
  if (state.section === scan.id) render({cascade: true});
}

function beginScan() {
  if (state.scan) finishScan(true);
  notice.textContent = "Analyzing sample data.";
  const scan = {id: state.section, progress: 0};
  state.scan = scan;
  if (scan.id === "smartScan") state.compact = true;
  render({cascade: scan.id === "smartScan"});
  scan.timer = setInterval(() => {
    scan.progress = Math.min(100, scan.progress + 4);
    if (scan.progress === 100) finishScan(false);
    else if (state.section === scan.id) {
      setProgress(scan.progress);
      if (scan.id === "smartScan" && scan.progress % 20 === 0) {
        updateSmartTiles(scan.progress);
      }
    }
  }, 125);
}

function showConfirmation(kind) {
  const count = kind === "smart" ? state.smartChoices.size : state.selected.size;
  if (!count) return;
  state.confirm = {kind, section: state.section, selected: [...state.selected]};
  dialog.querySelector("[data-confirm-copy]").textContent = "Apply the selection to " + count +
    (kind === "smart" ? " sample categories." : " sample items.") + " This only changes the demo.";
  dialog.returnValue = "";
  dialog.showModal();
}

root.addEventListener("click", (event) => {
  const target = event.target.closest("button[data-action]");
  if (!target || !root.contains(target)) return;
  const {action, id, index} = target.dataset;
  switch (action) {
    case "section": {
      const direction = Math.sign(keys.indexOf(id) - keys.indexOf(state.section));
      state.section = id; state.detail = null; state.selected.clear(); state.reviewFromSmart = false; render({direction});
      navigation.querySelector('[aria-current="true"]').focus({preventScroll: true});
      break;
    }
    case "collapse": state.compact = !state.compact; render(); break;
    case "scan": beginScan(); break;
    case "stop": finishScan(true); break;
    case "restart":
      state.results.delete(state.section);
      if (state.section === "smartScan") {
        state.smartDone = false;
        state.smartChoices = new Set(["cleanup"]);
      }
      state.detail = null;
      render();
      break;
    case "review":
      state.section = id;
      state.reviewFromSmart = true;
      state.results.set(id, "complete");
      render({direction: 1});
      break;
    case "back-smart": state.section = "smartScan"; state.reviewFromSmart = false; render({direction: -1}); break;
    case "detail": state.detail = Number(index); state.selected.clear(); render({direction: 1}); break;
    case "back": state.detail = null; state.selected.clear(); render({direction: -1}); break;
    case "filter": state.activityFilter = id; render(); break;
    case "confirm-items": showConfirmation("items"); break;
    case "confirm-smart": showConfirmation("smart"); break;
  }
});

root.addEventListener("change", (event) => {
  const input = event.target;
  const scope = input.dataset.choice ? state.smartChoices : state.selected;
  const id = input.dataset.choice ?? input.dataset.item;
  if (!id) return;
  if (input.checked) scope.add(id);
  else scope.delete(id);
  const confirmButton = input.dataset.choice ? actionButton : scene.querySelector("[data-action=confirm-items]");
  confirmButton.disabled = !scope.size;
});

dialog.addEventListener("close", () => {
  const update = state.confirm;
  state.confirm = null;
  if (!update || dialog.returnValue !== "apply") return;
  if (update.kind === "smart") {
    for (const id of state.smartChoices) {
      const groups = id === "myFiles" ? [1] : modules[id].groups.map((_, index) => index);
      groups.forEach((group) => modules[id].groups[group].slice(1).forEach((_, index) => state.changed.add(itemKey(id, group, index))));
    }
    state.smartChoices.clear();
    state.smartDone = true;
  } else {
    update.selected.forEach((key) => state.changed.add(key));
    state.selected.clear();
  }
  state.history.unshift({title: modules[update.section].name + " changes applied", detail: "Sample changes · just now", kind: "Changes"});
  notice.textContent = "Changes applied to the demo.";
  render();
});

render();
root.hidden = false;
