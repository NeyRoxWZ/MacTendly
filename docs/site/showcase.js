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
      ["Developer Junk", ["Xcode build cache", "No sample files"]],
    ],
  },
  protection: {
    name: "Protection",
    palette: ["6424c4", "190542", "d0b2ff", "9a40ff", "c42a9c"],
    subtitle: "Check for malware and review privacy, permissions, and macOS security.",
    summary: ["Nothing found", "288 sample files checked"],
    actions: {1: "Clear"},
    groups: [
      ["Malware", ["ClamAV 1.4.7", "Signatures are up to date"]],
      ["Privacy", ["Safari browsing data", "248 sample entries"], ["Chrome cookies", "56 sample entries"]],
      ["App Permissions", ["Notes", "Files and folders"], ["Camera Studio", "Camera and microphone"]],
      ["Startup Items", ["Sample sync helper", "Enabled at login"]],
      ["macOS Security", ["FileVault", "On"], ["Gatekeeper", "On"], ["Firewall", "On"]],
      ["Password Generator"],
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
      ["Crashing Apps", ["Photo Desk", "2 sample crash reports"]],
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
// Order and English labels from MacTendly’s ToolsView.
const sampleTools = [
  ["screenCleaning", "Screen cleaning", "Black screen and paused keyboard for one minute, while you wipe everything.", "Open", "tools"],
  ["adBlock", "Ad blocker", "Opens the official page of the free extension suited to your browser.", "Open", "tools"],
  ["aiJunk", "AI junk", "Caches and models left by AI tools.", "Scan", "cleanup"],
  ["leftovers", "App leftovers", "Files from apps you already removed.", "Scan", "applications"],
  ["permissions", "Application permissions", "Camera, microphone, files: check who can access what.", "Open", "protection"],
  ["background", "Background items", "Agents and services started without telling you.", "Scan", "performance"],
  ["brokenPreferences", "Broken preferences", "Find app preference files with an unreadable format.", "Scan", "tools"],
  ["crashes", "Crashing apps", "From macOS reports over the last 30 days.", "Scan", "performance"],
  ["deletedAccounts", "Deleted accounts", "Find the archives kept by macOS and see how much space they use.", "Open", "performance"],
  ["devJunk", "Developer tools", "Leftovers from Xcode, Homebrew, npm, Docker, etc.", "Scan", "cleanup"],
  ["downloads", "Downloads", "Sorted by the app they came from.", "Scan", "myFiles"],
  ["duplicates", "Duplicates", "Identical files, compared byte by byte.", "Scan", "myFiles"],
  ["large", "Large and old files", "Everything over 50 MB.", "Scan", "myFiles"],
  ["login", "Login items", "What starts when you log in.", "Scan", "performance"],
  ["systemProtection", "macOS protections", "FileVault, firewall, Gatekeeper: are they on?", "Open", "protection"],
  ["mail", "Mail attachments", "Local copies of attachments you already opened.", "Scan", "cleanup"],
  ["maintenance", "Maintenance tasks", "DNS, Spotlight, permissions, Time Machine snapshots.", "Scan", "performance"],
  ["malware", "Malware", "Quick antivirus scan, if you turned it on.", "Scan", "protection"],
  ["passwords", "Password generator", "Strong passwords or passphrases, created on your Mac.", "Open", "protection"],
  ["privacy", "Privacy", "History, cookies and recent items.", "Scan", "protection"],
  ["similar", "Similar images", "Nearly identical photos, to compare before sorting.", "Scan", "myFiles"],
  ["diagnosis", "Slowdown diagnosis", "30 seconds of measurements to find the cause.", "Scan", "performance"],
  ["storageMap", "Storage Map", "What fills your disk, folder by folder.", "Open", "storageMap"],
  ["systemJunk", "System junk", "Caches and logs your Mac recreates.", "Scan", "cleanup"],
  ["trash", "Trash bins", "Trash on this Mac and connected disks.", "Scan", "cleanup"],
  ["uninstaller", "Uninstaller", "Remove an app with all its files.", "Scan", "applications"],
  ["updates", "Updates", "New versions of your apps.", "Scan", "applications"],
];
const smartCategories = {cleanup: 0, protection: 0, performance: 3, applications: 1, myFiles: 1};
const state = {
  section: "smartScan", compact: false, detail: null, scan: null, confirm: null, smartDone: false, reviewFromSmart: false,
  results: new Map(), changed: new Set(), selected: new Set(),
  smartChoices: new Set(["cleanup"]), activityFilter: "All", activityPanel: null,
  favorites: new Set(), toolQuery: "", provider: 0, largeOnly: false,
  storageStyle: "Bubbles", storageFolder: null, storageTarget: "Macintosh HD", fileTarget: "Downloads",
  protectionTarget: "Quick", unwantedApps: false,
  detailGroup: 0, detailQuery: "", detailSort: "Size", status: "",
  history: [{ title: "Smart Scan completed", detail: "Sample activity", kind: "Scans" }],
};

const demoGuide = [...document.querySelectorAll("[data-demo-guide] li")];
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
  insertDemoMarkup(navigation, keys.map((id) => button(
    glyph(id) + '<span class="demo-nav-label">' + modules[id].name + "</span>",
    "section", 'data-id="' + id + '" title="' + modules[id].name + '" aria-label="' + modules[id].name +
    '"' + ((state.reviewFromSmart ? "smartScan" : state.section) === id ? ' aria-current="true"' : ""), "demo-nav-button"
  )).join(""));
  const toggle = root.querySelector(".demo-collapse");
  const caption = state.compact ? "Expand sidebar" : "Collapse sidebar";
  toggle.setAttribute("aria-label", localizedText(caption));
  toggle.title = localizedText(caption);
}

function hero(id, scanning = false) {
  const section = modules[id];
  const features = section.features ?? section.groups.map(([title]) => title);
  const featureGlyphs = id === "smartScan" ? ["cleanup", "performance", "protection"] : [];
  const scanTitles = {cleanup: "Finding junk files…", protection: "Checking for threats…",
    performance: "Measuring performance…", applications: "Checking apps…", myFiles: "Comparing files…", storageMap: "Reading storage…"};
  const title = scanning ? scanTitles[id] : section.title ?? section.name;
  return '<div class="demo-stage"><img class="demo-art" alt="" src="' + art(id) + '">' +
    '<div class="demo-intro"><h3>' + title + '</h3><p>' + section.subtitle + "</p><ul>" +
    features.map((title, index) => "<li>" + glyph(featureGlyphs[index] ?? id) + title + "</li>").join("") +
    "</ul>" + (!scanning && id === "storageMap" ? targetSelect("Location", "storageTarget", ["Macintosh HD", "Home", "Downloads"]) :
      !scanning && id === "myFiles" ? targetSelect("Location", "fileTarget", ["Downloads", "Home", "Pictures", "Photos Library"]) :
      !scanning && id === "protection" ? targetSelect("Scan type", "protectionTarget", ["Quick", "Intermediate", "Full", "Sample folder"]) +
        '<label class="demo-target-check"><input type="checkbox" data-unwanted' + (state.unwantedApps ? " checked" : "") +
        '> Look for potentially unwanted apps</label>' : "") +
    (id === "smartScan" ? '<p class="demo-last">Last scan: Today at 9:42</p>' : "") + "</div></div>";
}

function setProgress(progress) {
  ring.style.setProperty("--scan-progress", progress);
  ring.setAttribute("aria-valuenow", progress);
}

function setAction(label, command, enabled = true, progress = null) {
  action.hidden = !label;
  actionButton.textContent = localizedText(label);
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

const resultTitles = {
  cleanup: "Here’s what we found", protection: "Here’s the state of your protection",
  performance: "Here’s how your Mac is doing", applications: "Here are your apps", myFiles: "Here’s what we found",
};
const resultValues = {
  cleanup: [["3.48 GB", "System and app caches"], ["530 MB", "Downloaded models"], ["189 MB", "Local attachments"], ["61 MB", "In the Trash"], ["Zero KB", "No sample files"]],
  protection: [["Nothing found", "288 sample files scanned"], ["2", "Types of browsing traces"], ["2", "Sensitive settings"], ["1", "Starts with macOS"], ["3/3", "Protections active"], ["New", "Password generator"]],
  performance: [["2", "Maintenance tasks"], ["2", "Login items"], ["1", "Background item"], ["All clear", "30 seconds of sample measurements"], ["1", "App with crash reports"]],
  applications: [["12", "Sample apps"], ["2 updates", "Available to install"], ["186 MB", "App leftovers"], ["1", "Extension"]],
  myFiles: [["5.7 GB", "Large files"], ["19.1 MB", "Recoverable from duplicates"], ["3.1 MB", "Similar photos"], ["1.1 GB", "Downloads"]],
};

function moduleResults(id) {
  const module = modules[id];
  const partial = state.results.get(id) === "partial";
  const groups = partial ? module.groups.slice(0, Math.ceil(module.groups.length / 2)) : module.groups;
  const back = button("↶ Start over", "restart", "", "demo-plain");
  return '<div class="demo-results">' + resultHeader(module.name, back) +
    '<h3>' + (partial ? "Scan stopped — partial results" : resultTitles[id]) + "</h3>" +
    '<div class="demo-grid demo-module-grid" data-module="' + id + '">' + groups.map(([title, ...rows], group) => {
      const rowKeys = rows.map((_, index) => itemKey(id, group, index)).filter((key) => !state.changed.has(key));
      const [value, caption] = resultValues[id][group];
      const selectable = (id === "cleanup" || id === "myFiles") && rowKeys.length > 0;
      const selected = rowKeys.every((key) => state.selected.has(key));
      return '<article class="demo-tile"><div class="demo-tile-label">' +
        (selectable ? '<label><input type="checkbox" data-group="' + group + '"' + (selected ? " checked" : "") + "> " + title + "</label>" : title) +
        '</div><div class="demo-tile-detail"><strong>' + (rows.length && !rowKeys.length ? "Reviewed" : value) + "</strong><div><span>" +
        caption + '</span>' + button("Review", "detail", 'data-index="' + group + '" aria-label="Review ' + title + '"') +
        "</div></div></article>";
    }).join("") + "</div></div>";
}

function itemKey(id, group, index) {
  return id + ":" + group + ":" + index;
}

function managerAction(id) {
  return id === "applications" ? ["Uninstall", "Update", "Remove", "Disable"][state.detail] :
    modules[id].actions?.[state.detail] ?? modules[id].action;
}

function managerRows(id, grouped) {
  const [, ...rows] = modules[id].groups[state.detail];
  const action = managerAction(id);
  const items = grouped ? rows.slice(state.detailGroup, state.detailGroup + 1) : rows;
  const html = items.map(([label, caption], index) => {
    const key = itemKey(id, state.detail, grouped ? state.detailGroup : index);
    if (id === "cleanup" && !localizedText(label).toLowerCase().includes(state.detailQuery.trim().toLowerCase())) return "";
    const changed = state.changed.has(key);
    const mark = action && !changed ? '<input type="checkbox" data-item="' + key + '" aria-label="Select ' +
      label + '"' + (state.selected.has(key) ? " checked" : "") + ">" : changed ? '<span class="demo-complete">Done</span>' : "";
    return '<li>' + glyph(id) + '<div><strong>' + label + '</strong><span>' + caption + "</span></div>" + mark + "</li>";
  }).join("");
  return html || (items.length ? '<li>No matching files.</li>' : "");
}

function detailView(id) {
  const module = modules[id];
  const [title, ...rows] = module.groups[state.detail];
  const grouped = id === "cleanup" || id === "myFiles";
  const action = managerAction(id);
  const cleanupTools = id === "cleanup" ?
    '<div class="demo-manager-controls"><input type="search" aria-label="Search files" placeholder="Search files" data-detail-search>' +
    '<select aria-label="Sort files" data-detail-sort><option>Size</option><option' +
    (state.detailSort === "Name" ? " selected" : "") + '>Name</option></select></div>' : "";
  const groupRows = rows.map(([label, caption], index) => ({label, caption, index}));
  if (state.detailSort === "Name" && id === "cleanup") groupRows.sort((a, b) => localizedText(a.label).localeCompare(localizedText(b.label), siteLanguage.value));
  const groups = grouped ? '<nav aria-label="Result groups" class="demo-manager-groups"><h4>' + title + '</h4>' +
    groupRows.map(({label, caption, index}) => button('<strong>' + label + '</strong><small>' + caption + '</small>', "result-group", 'data-index="' + index +
      '"' + (index === state.detailGroup ? ' aria-current="true"' : ""), "demo-manager-tab")).join("") + "</nav>" : "";
  return '<div class="demo-manager' + (grouped ? " demo-grouped-manager" : "") + '">' +
    resultHeader(module.name + " Manager", button("‹ Back", "back", "", "demo-plain")) + cleanupTools +
    '<div class="demo-manager-body"><nav aria-label="' + module.name + ' categories" class="demo-manager-nav">' +
    module.groups.map(([label], index) => button(label, "detail", 'data-index="' + index +
      '"' + (index === state.detail ? ' aria-current="true"' : ""), "demo-manager-tab")).join("") +
    '</nav>' + groups + '<div class="demo-detail">' +
    (grouped && rows.length ? '<h4>' + rows[state.detailGroup][0] + '</h4>' : "") +
    (id === "myFiles" && state.detail === 1 ? '<p class="demo-manager-note">Identical content. Keep at least one copy.</p>' : "") +
    '<ul class="demo-rows">' + managerRows(id, grouped) + "</ul>" +
    (id === "protection" && state.detail === 0 ? '<p class="demo-manager-note">No known threats in the 288 sample files scanned.</p>' : "") +
    (id === "protection" && state.detail === 5 ?
      '<div class="demo-password"><label>Length <input type="range" min="12" max="32" value="20"></label>' +
      '<p>Example only. Do not use this as a password.</p><output aria-live="polite"></output>' +
      button("Generate", "password", "", "demo-button demo-primary") + "</div>" : "") + "</div></div>" +
    (action ? '<footer class="demo-manager-footer"><span data-selection-count>' + state.selected.size + ' selected</span>' +
      button(action, "confirm-items", state.selected.size ? "" : "disabled", "demo-button demo-primary") + "</footer>" : "") +
    "</div>";
}

function toolCards() {
  const query = state.toolQuery.trim().toLowerCase();
  const matches = sampleTools.filter(([, name, description]) => (localizedText(name) + " " + localizedText(description)).toLowerCase().includes(query));
  const ordered = [...matches.filter(([id]) => state.favorites.has(id)), ...matches.filter(([id]) => !state.favorites.has(id))];
  return ordered.length ? ordered.map(([id, name, description, label, icon]) => {
    const favorite = state.favorites.has(id);
    return '<article class="demo-tool"><div class="demo-tool-top">' + glyph(icon) +
      button(favorite ? "★" : "☆", "favorite", 'data-id="' + id + '" aria-pressed="' + favorite +
        '" aria-label="Favorite ' + name + '"', "demo-tool-star") +
      "</div><h4>" + name + "</h4><p>" + description + '</p><div class="demo-tool-bottom">' +
      button(label, "tool", 'aria-label="' + label + ' ' + name + '"') + "</div></article>";
  }).join("") : '<p class="demo-explainer">No matching tools.</p>';
}

function toolsView() {
  return '<div class="demo-scroll-page"><header class="demo-scroll-header"><div><h3>My Tools</h3>' +
    '<p>Each tool, directly, without a full scan.</p></div>' +
    '<input type="search" aria-label="Search tools" placeholder="Search tools" data-tool-search></header>' +
    '<div class="demo-tools" data-tool-list>' + toolCards() + "</div></div>";
}

const activityLinks = [["Space Freed", "cleanup", "4.26 GB"], ["Maintenance", "performance", "3 tasks"],
  ["Protection", "protection", "Nothing found"], ["Cloud", "cloud", "5.7 GB local"]];

function activityView() {
  const {activityPanel, activityFilter, history} = state;
  if (activityPanel === "History") {
    const events = history.filter((event) => activityFilter === "All" || event.kind === activityFilter);
    return '<section class="demo-manager demo-activity-panel">' +
      resultHeader(activityPanel, button("‹ Back", "activity-back", "", "demo-plain")) +
      '<div class="demo-detail"><div class="demo-filters" aria-label="Filter activity">' +
      ["All", "Scans", "Changes"].map((filter) => button(filter, "filter",
        'data-id="' + filter + '" aria-pressed="' + (activityFilter === filter) + '"')).join("") +
      '</div><ul class="demo-rows">' + (events.length ? events.map(({title, detail}) =>
        '<li>' + glyph("activity") + '<div><strong>' + title + '</strong><span>' + detail + "</span></div></li>"
      ).join("") : "<li>No activity for this filter.</li>") + "</ul></div></section>";
  }
  if (activityPanel === "Recommendations") {
    return '<section class="demo-manager demo-activity-panel">' +
      resultHeader(activityPanel, button("‹ Back", "activity-back", "", "demo-plain")) +
      '<div class="demo-detail"><ul class="demo-rows"><li><div><strong>Review available updates</strong>' +
      '<span>2 apps have sample updates.</span></div>' + button("Open", "section", 'data-id="applications"', "demo-button demo-primary") +
      "</li></ul></div></section>";
  }
  return '<div class="demo-scroll-page"><header class="demo-scroll-header"><div><h3>My Activity</h3>' +
    '<p>See how your Mac is doing.</p></div>' + button("History", "activity-panel", 'data-id="History"') +
    '</header><div class="demo-activity-grid"><div class="demo-activity-stack">' +
    '<article><h4>Mac Health</h4><strong>Good</strong><p>Based on your latest sample scan.</p></article>' +
    '<article><h4>Recommendations</h4><p>Review 2 available app updates.</p>' +
    button("View all", "activity-panel", 'data-id="Recommendations"') +
    '</article></div><div class="demo-activity-metrics">' + activityLinks.map(([label, id, summary]) =>
      button(glyph(id) + "<span>" + label + "</span><strong>" + summary + "</strong>", "section", 'data-id="' + id + '"',
        "demo-activity-metric")).join("") + "</div></div></div>";
}

function targetSelect(label, key, values) {
  return '<label class="demo-target">' + label + '<select data-target="' + key + '">' +
    values.map((value) => "<option" + (state[key] === value ? " selected" : "") + ">" + value + "</option>").join("") +
    "</select></label>";
}

function cloudHome(scanning = false) {
  return '<div class="demo-stage"><img class="demo-art" alt="" src="' + art("cloud") + '">' +
    '<div class="demo-intro"><h3>' + (scanning ? "Analyzing…" : "Cloud Cleanup") + "</h3><p>" + modules.cloud.subtitle + "</p>" +
    (scanning ? '<p>' + modules.cloud.groups[state.provider][0] + '</p>' :
      '<div class="demo-provider-list">' + modules.cloud.groups.map(([name], index) =>
        button(name + ' <span aria-hidden="true">›</span>', "provider", 'data-index="' + index + '"')).join("") + "</div>") +
    "</div></div>";
}

function cloudResults() {
  const [provider, ...files] = modules.cloud.groups[state.provider];
  const canFree = state.provider === 0;
  return '<div class="demo-results">' + resultHeader("Cloud Cleanup", button("‹ Back", "restart", "", "demo-plain")) +
    '<div class="demo-special-header"><div><h3>' + provider + '</h3><p>Downloaded copies</p></div>' +
    '<label><input type="checkbox" data-large-only' + (state.largeOnly ? " checked" : "") + '> Large files only</label></div>' +
    '<ul class="demo-special-list demo-rows">' + files.map(([label, caption], index) => {
      if (state.largeOnly && (index > 0 || state.provider === 2)) return "";
      const key = itemKey("cloud", state.provider, index);
      const changed = state.changed.has(key);
      return '<li>' + glyph("cloud") + '<div><strong>' + label + '</strong><span>' + caption + '</span></div>' +
        (changed ? '<span class="demo-complete">Done</span>' : canFree ?
          '<input type="checkbox" data-item="' + key + '" aria-label="Select ' + label + '"' +
          (state.selected.has(key) ? " checked" : "") + ">" : "") + "</li>";
    }).join("") + "</ul></div>";
}

function storageResults() {
  const folder = state.storageFolder;
  const groups = modules.storageMap.groups;
  const entries = folder === null ? groups.map(([name], index) => [name, ["23.9 GB", "39.0 GB", "52.6 GB", "26.0 GB"][index]]) :
    groups[folder].slice(1);
  const title = folder === null ? state.storageTarget : groups[folder][0];
  return '<div class="demo-results">' + resultHeader("Storage Map", button("‹ Back", folder === null ? "restart" : "storage-up", "", "demo-plain")) +
    '<div class="demo-special-header"><div><h3>' + title + '</h3><p>Sample storage</p></div><div class="demo-filters">' +
    ["Bubbles", "Rings"].map((style) => button(style, "storage-style", 'data-id="' + style +
      '" aria-pressed="' + (state.storageStyle === style) + '"')).join("") + '</div></div><div class="demo-storage">' +
    '<ul class="demo-storage-list demo-rows">' + entries.map(([name, size], index) => '<li>' + glyph("storageMap") +
      '<div><strong>' + name + '</strong><span>' + size + '</span></div>' + (folder === null ?
        button("›", "folder", 'data-index="' + index + '" aria-label="Open ' + name + '"') : "") + "</li>").join("") +
    '</ul><div class="demo-storage-chart" data-style="' + state.storageStyle + '">' + entries.map(([name, size], index) => {
      const label = "<span>" + name + "</span><strong>" + size + "</strong>";
      return folder === null ? button(label, "folder", 'data-index="' + index + '"', "demo-bubble") :
        '<div class="demo-bubble">' + label + "</div>";
    }).join("") + "</div></div></div>";
}

function present(view, direction = 0, cascade = false) {
  const previousScroll = scene.scrollTop;
  const wasManager = !!scene.querySelector(".demo-manager");
  scene.getAnimations({subtree: true}).forEach((animation) => animation.cancel());
  const template = document.createElement("template");
  template.innerHTML = view;
  scene.classList.toggle("demo-has-manager", !!template.content.querySelector(".demo-manager"));
  const isManager = scene.classList.contains("demo-has-manager");
  const opening = !wasManager && isManager;
  const closing = wasManager && !isManager;
  outgoingPage?.remove();
  if (direction && !reducedMotion.matches && scene.firstElementChild) {
    const outgoing = scene.cloneNode(true);
    outgoing.classList.add("demo-outgoing");
    outgoing.removeAttribute("data-demo-main");
    outgoing.inert = true;
    outgoing.setAttribute("aria-hidden", "true");
    outgoing.style.transformOrigin = "center bottom";
    scene.after(outgoing);
    outgoing.scrollTop = previousScroll;
    outgoingPage = outgoing;
    outgoing.animate([
      {transform: "none", opacity: 1},
      closing ? {transform: "scale(.94)", opacity: 0} :
        {transform: opening ? "none" : "translateY(" + (-64 * direction) + "px)", opacity: 0, filter: opening ? "none" : "blur(14px)"},
    ], {duration: closing ? 300 : 225, easing: "ease-in-out"}).finished.then(() => outgoing.remove(), () => outgoing.remove());
  }
  if (siteLanguage.value === "fr") localizableContent(template.content).forEach((translate) => translate());
  scene.replaceChildren(template.content);
  scene.scrollTop = direction ? 0 : previousScroll;
  if (reducedMotion.matches) return;
  if (direction) {
    scene.animate([
      {transform: opening ? "translateY(60%)" : closing ? "none" : "translateY(" + (80 * direction) + "px)", opacity: 0,
        filter: opening || closing ? "none" : "blur(16px)"},
      {transform: "none", opacity: 1, filter: "none"},
    ], {duration: 450, easing: "cubic-bezier(.42,0,.58,1)"});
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
  const module = modules[state.reviewFromSmart ? "smartScan" : section];
  ["top", "bottom", "accent", "button", "glow"].forEach((name, index) => {
    frame.style.setProperty("--demo-" + name, "#" + module.palette[index]);
  });
  frame.classList.toggle("demo-compact", state.compact || state.detail !== null);
  renderNavigation();
  let view;
  let control = ["", ""];
  if (section === "tools") view = toolsView();
  else if (section === "activity") view = activityView();
  else if (scan?.id === section) {
    view = section === "smartScan" ? smartTiles(true) : section === "cloud" ? cloudHome(true) : hero(section, true);
    control = section === "applications" ? ["…", "", false] :
      ["Stop", "stop", true, ["cloud", "myFiles"].includes(section) ? null : scan.progress];
  } else if (section === "smartScan" && state.smartDone) {
    view = '<div class="demo-results">' + resultHeader("Smart Scan") +
      '<h3>Done</h3><p class="demo-explainer">Your selected sample changes have been applied.</p></div>';
    control = ["Done", "restart"];
  } else if (state.detail !== null) view = detailView(section);
  else if (state.results.has(section)) {
    view = section === "smartScan" ? smartTiles() : section === "storageMap" ? storageResults() :
      section === "cloud" ? cloudResults() : moduleResults(section);
    if (section === "cloud" && state.provider === 0) control = ["Free up space", "confirm-items", !!state.selected.size];
    if (section === "cleanup" || section === "myFiles") control = [section === "cleanup" ? "Clean" : "Delete", "confirm-items", !!state.selected.size];
    if (section === "smartScan") control = ["Run", "confirm-smart", !!state.smartChoices.size];
  } else {
    view = section === "cloud" ? cloudHome() : hero(section);
    if (section !== "cloud") control = ["Scan", "scan"];
  }
  present(view, direction, cascade);
  const fileSearch = scene.querySelector("[data-detail-search]");
  if (fileSearch) fileSearch.value = state.detailQuery;
  const toolSearch = scene.querySelector("[data-tool-search]");
  if (toolSearch) toolSearch.value = state.toolQuery;
  setAction(...control);
  const step = state.reviewFromSmart || state.smartDone ? 2 : state.results.has("smartScan") ? 1 : 0;
  demoGuide.forEach((item, index) => {
    if (index === step) item.setAttribute("aria-current", "step");
    else item.removeAttribute("aria-current");
  });
  notice.textContent = localizedText(state.status);
  if (scan?.id === "smartScan" && section === scan.id) updateSmartTiles(scan.progress);
}

function finishScan(partial) {
  const scan = state.scan;
  clearInterval(scan.timer);
  state.results.set(scan.id, partial ? "partial" : "complete");
  state.history.unshift({title: modules[scan.id].name + (partial ? " stopped" : " completed"), detail: "Simulated scan · just now", kind: "Scans"});
  state.scan = null;
  state.status = partial ? "Sample scan stopped." : "Sample scan complete.";
  notice.textContent = localizedText(state.status);
  if (state.section === scan.id) {
    if (scan.id === "cleanup") {
      modules.cleanup.groups[0].slice(1).forEach((_, index) => {
        const key = itemKey("cleanup", 0, index);
        if (!state.changed.has(key)) state.selected.add(key);
      });
    }
    render({cascade: true});
  }
}

function beginScan() {
  if (state.scan) finishScan(true);
  state.selected.clear();
  state.status = "Analyzing sample data.";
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
  dialog.querySelector("[data-confirm-copy]").textContent = siteLanguage.value === "fr"
    ? "Appliquer la sélection à " + count + (kind === "smart" ? (count === 1 ? " catégorie" : " catégories") : (count === 1 ? " élément" : " éléments")) + " de la démo ?"
    : "Apply the selection to " + count + (kind === "smart" ? " sample categories." : " sample items.") + " This only changes the demo.";
  dialog.returnValue = "";
  dialog.showModal();
}

root.addEventListener("click", (event) => {
  const target = event.target.closest("button[data-action]");
  if (!target || !root.contains(target)) return;
  const {action, id, index} = target.dataset;
  switch (action) {
    case "section": {
      const direction = Math.sign(keys.indexOf(id) - keys.indexOf(state.reviewFromSmart ? "smartScan" : state.section));
      state.section = id; state.detail = null; state.activityPanel = null; state.selected.clear(); state.reviewFromSmart = false; render({direction});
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
      state.selected.clear();
      state.storageFolder = null;
      render({direction: -1});
      break;
    case "review":
      state.section = id;
      state.reviewFromSmart = true;
      state.detail = smartCategories[id];
      state.detailGroup = 0;
      state.detailQuery = "";
      state.selected.clear();
      render({direction: 1});
      break;
    case "detail": {
      const wasManager = state.detail !== null;
      state.detail = Number(index);
      state.detailGroup = 0;
      state.detailQuery = "";
      if (!["cleanup", "myFiles"].includes(state.section)) state.selected.clear();
      render({direction: wasManager ? 0 : 1});
      if (wasManager) {
        scene.querySelector('.demo-manager-nav [aria-current="true"]').focus({preventScroll: true});
        if (!reducedMotion.matches) scene.querySelector(".demo-detail").animate([{opacity: .3}, {opacity: 1}],
          {duration: 220, easing: "ease-out"});
      }
      break;
    }
    case "result-group":
      state.detailGroup = Number(index);
      render();
      scene.querySelector('.demo-manager-groups [aria-current="true"]').focus({preventScroll: true});
      break;
    case "back":
      if (state.reviewFromSmart) state.section = "smartScan";
      state.reviewFromSmart = false;
      state.detail = null;
      state.selected.clear();
      render({direction: -1});
      break;
    case "favorite":
      if (state.favorites.has(id)) state.favorites.delete(id);
      else state.favorites.add(id);
      insertDemoMarkup(scene.querySelector("[data-tool-list]"), toolCards());
      scene.querySelector('[data-action="favorite"][data-id="' + id + '"]').focus({preventScroll: true});
      break;
    case "password": {
      const length = Number(scene.querySelector(".demo-password input").value);
      const example = "Mt!Demo2026#SampleOnly?AaBbCcDdEe";
      scene.querySelector(".demo-password output").textContent = example.slice(0, length);
      break;
    }
    case "activity-panel": state.activityPanel = id; render({direction: 1}); break;
    case "activity-back": state.activityPanel = null; render({direction: -1}); break;
    case "filter":
      state.activityFilter = id;
      render();
      scene.querySelector('[data-action="filter"][aria-pressed="true"]').focus({preventScroll: true});
      break;
    case "provider":
      state.provider = Number(index);
      state.largeOnly = false;
      state.selected.clear();
      beginScan();
      break;
    case "folder": state.storageFolder = Number(index); render({direction: 1}); break;
    case "storage-up": state.storageFolder = null; render({direction: -1}); break;
    case "storage-style":
      state.storageStyle = id;
      render();
      scene.querySelector('[data-action="storage-style"][aria-pressed="true"]').focus({preventScroll: true});
      break;
    case "confirm-items": showConfirmation("items"); break;
    case "confirm-smart": showConfirmation("smart"); break;
  }
});

root.addEventListener("input", (event) => {
  if (event.target.matches("[data-tool-search]")) {
    state.toolQuery = event.target.value;
    insertDemoMarkup(scene.querySelector("[data-tool-list]"), toolCards());
  } else if (event.target.matches("[data-detail-search]")) {
    state.detailQuery = event.target.value;
    insertDemoMarkup(scene.querySelector(".demo-detail .demo-rows"), managerRows(state.section, true));
  }
});

root.addEventListener("change", (event) => {
  const input = event.target;
  if (input.matches("[data-detail-sort]")) {
    state.detailSort = input.value;
    render();
    scene.querySelector("[data-detail-sort]").focus({preventScroll: true});
    return;
  }
  if (input.dataset.target) {
    state[input.dataset.target] = input.value;
    return;
  }
  if (input.matches("[data-unwanted]")) {
    state.unwantedApps = input.checked;
    return;
  }
  if (input.dataset.group !== undefined) {
    const id = state.section;
    const group = Number(input.dataset.group);
    modules[id].groups[group].slice(1).forEach((_, index) => {
      const key = itemKey(id, group, index);
      if (state.changed.has(key)) return;
      if (input.checked) state.selected.add(key);
      else state.selected.delete(key);
    });
    actionButton.disabled = !state.selected.size;
    return;
  }
  if (input.matches("[data-large-only]")) {
    state.largeOnly = input.checked;
    state.selected.clear();
    render();
    scene.querySelector("[data-large-only]").focus({preventScroll: true});
    return;
  }
  const scope = input.dataset.choice ? state.smartChoices : state.selected;
  const id = input.dataset.choice ?? input.dataset.item;
  if (!id) return;
  if (input.checked) scope.add(id);
  else scope.delete(id);
  const confirmButton = input.dataset.choice || state.section === "cloud" ? actionButton : scene.querySelector("[data-action=confirm-items]");
  confirmButton.disabled = !scope.size;
  const count = scene.querySelector("[data-selection-count]");
  if (count) count.textContent = localizedText(scope.size + " selected");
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
  state.status = "Changes applied to the demo.";
  render();
});

siteLanguage.onChange(() => render());
render();
root.hidden = false;
