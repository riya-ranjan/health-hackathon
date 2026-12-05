const main = document.querySelector("#main");
const statusLabels = {
  gap: "Open gap",
  met: "Met",
  unverifiable: "Unverifiable",
  excluded: "Excluded",
  not_eligible: "Not eligible",
};
const dollars = new Intl.NumberFormat("en-US", {
  style: "currency", currency: "USD", maximumFractionDigits: 0,
});
const stepKinds = {
  lab_order: "Lab",
  virtual_visit: "Visit",
  rx_renewal: "Rx",
  device_ship: "Device",
  patient_message: "Message",
};
const approvedSteps = new Set();

function node(tag, className, ...children) {
  const element = document.createElement(tag);
  if (className) element.className = className;
  element.append(...children.filter(child => child != null));
  return element;
}

function link(text, href, className) {
  const anchor = node("a", className, text);
  anchor.href = href;
  return anchor;
}

function badge(text, status = "") {
  return node("span", `provider-badge ${status}`, text);
}

function programs(measure) {
  const { hedis, mips, ecqm, access } = measure.programs;
  return [hedis && `HEDIS ${hedis}`, mips && `MIPS ${mips}`, ecqm,
    access && `CMS ACCESS ${access}`].filter(Boolean).join(" · ") || measure.id;
}

function sources(urls) {
  const links = (urls ?? []).filter(url => /^https?:\/\//i.test(url));
  if (!links.length) return null;
  return node("div", "provider-sources", ...links.map((url, i) =>
    link(links.length === 1 ? "Measure source" : `Measure source ${i + 1}`, url)));
}

function facts(rows) {
  return node("dl", "provider-facts", ...rows.map(([label, value]) =>
    node("div", "", node("dt", "", label), node("dd", "", value))));
}

function section(title, ...children) {
  return node("section", "provider-section", node("h2", "", title), ...children);
}

function patientSection(title, ...children) {
  return node("section", "provider-section", node("h3", "", title), ...children);
}

function pageHeader(kicker, title, description, action) {
  return node("div", "provider-page-header",
    node("div", "", node("p", "provider-kicker", kicker), node("h1", "", title),
      node("p", "care-muted", description)), action);
}

function performanceCard(measure, perf) {
  const states = ["met", "gap", "unverifiable"];
  const bar = node("div", "provider-bar", ...states.map(state => {
    const segment = node("span", state);
    segment.style.flexGrow = perf[state];
    if (!perf[state]) segment.hidden = true;
    return segment;
  }));
  bar.setAttribute("aria-hidden", "true");
  const citations = sources(measure.sources);
  return node("article", "care-card provider-card provider-scorecard",
    node("div", "provider-scorecard-heading", node("h3", "", measure.title),
      node("strong", "provider-rate", perf.rate == null ? "N/A" : `${perf.rate.toFixed(1)}%`)),
    node("p", "provider-meta", programs(measure)), bar,
    node("p", "provider-meta", `${perf.met} met · ${perf.gap} open · ${perf.unverifiable} unverifiable`),
    node("p", "provider-meta",
      `${perf.denominator} in denominator · ${perf.excluded} excluded · ${perf.not_eligible} not eligible`),
    citations ? node("details", "provider-citations",
      node("summary", "", "Measure sources"), citations) : null);
}

function patientPath(id) {
  return `/provider/patients/${encodeURIComponent(id)}`;
}

const accessUnits = { CBP: "mmHg", HBD: "percentage points", LDL: "mg/dL", WEIGHT: "BMI points" };

function isAccessMeasure(measure) {
  return Boolean(measure.programs.access) || ["CBP", "HBD"].includes(measure.id);
}

function accessBenchmark(result, measure) {
  if (!result || ["not_eligible", "excluded"].includes(result.status)) return null;
  const { detail, measure_id: id, status } = result;
  const distance = detail?.distance_to_target;
  let label;
  if (Number.isFinite(distance)) {
    const units = accessUnits[id] ?? "units";
    label = distance > 0 ? `${distance} ${units} above control target`
      : distance === 0 ? "At control cutoff (target is below)" : `${-distance} ${units} below control target`;
  } else if (measure.programs.access && status === "met") {
    label = "Benchmark met in model";
  } else {
    label = "Unverifiable from available ACCESS data";
  }
  return { label, source: measure.sources.find(url => url.includes("access-payments-amts-perf-targets")) };
}

function patientBenchmarks(patient, measures) {
  return patient.measures.filter(result => isAccessMeasure(measures[result.measure_id]))
    .map(result => [result, measures[result.measure_id], accessBenchmark(result, measures[result.measure_id])])
    .filter(([, , benchmark]) => benchmark);
}

function actionKey(patientId, action, step, index) {
  return JSON.stringify([patientId, action.measure, step.kind, step.label, index]);
}

function patientApprovals(patient) {
  return patient.actions.flatMap(action => (action.fulfillment?.steps ?? []).flatMap((step, index) =>
    step.status === "awaiting_clinician" ? [{ step, key: actionKey(patient.id, action, step, index) }] : []));
}

function approveButton(label, keys, refresh) {
  const button = node("button", "care-button provider-approve", label);
  button.type = "button";
  button.addEventListener("click", () => {
    keys.forEach(key => approvedSteps.add(key));
    refresh();
  });
  return button;
}

function worklistItem(item, index, payload, refresh) {
  const patient = payload.patients[item.patient_id];
  const measure = payload.measures[item.top_measure];
  const demographics = [item.age, item.sex === "male" ? "M" : item.sex === "female" ? "F" : null]
    .filter(value => value != null).join(" · ");
  const patientLink = link(item.name, patientPath(item.patient_id), "provider-patient-link");
  patientLink.dataset.patient = item.patient_id;
  const pending = patientApprovals(patient).filter(({ key }) => !approvedSteps.has(key));
  const suggested = pending[0];
  const benchmarks = patientBenchmarks(patient, payload.measures);
  const available = benchmarks.find(([, , benchmark]) => !benchmark.label.startsWith("Unverifiable"));
  const benchmark = available ?? benchmarks[0];
  const approve = suggested ? approveButton("Approve", [suggested.key], refresh) : null;
  approve?.setAttribute("aria-label", `Approve ${suggested.step.label} for ${item.name}`);
  const row = node("tr", "provider-row", node("td", "provider-rank", String(index + 1)),
    node("td", "", patientLink, node("small", "", demographics)),
    node("td", "", badge(measure.short_title, item.top_status),
      node("small", "", item.value ?? statusLabels[item.top_status])),
    node("td", "", benchmark ? node("div", "", benchmark[2].label, node("small", "", benchmark[1].short_title))
      : node("small", "", "No applicable benchmark")),
    node("td", "", suggested ? node("div", "", suggested.step.label,
      node("small", "", `${pending.length} awaiting sign-off`)) :
      node("small", "", patientApprovals(patient).length ? "Drafts approved" : "No draft to approve")),
    node("td", "", approve));
  row.dataset.patient = item.patient_id;
  row.dataset.search = [item.name, ...patient.conditions].join(" ").toLowerCase();
  return row;
}

function renderPanel(payload) {
  const { data_source: data, economics: econ, measures, performance, worklist } = payload;
  const open = Object.values(econ.gaps_by_measure).reduce((sum, count) => sum + count, 0);
  const missing = Object.values(performance).reduce((sum, perf) => sum + perf.unverifiable, 0);
  const scorecards = Object.values(measures)
    .sort((a, b) => Number(b.high_priority) - Number(a.high_priority) || a.id.localeCompare(b.id))
    .map(measure => performanceCard(measure, performance[measure.id]));
  const adjustment = data.adjustments;
  const search = node("input", "provider-search");
  search.type = "search";
  search.placeholder = "Search patients or diagnoses";
  search.setAttribute("aria-label", search.placeholder);
  const body = node("tbody", "");
  const list = node("div", "provider-list-scroll", node("table", "provider-worklist",
    node("thead", "", node("tr", "", ...["#", "Patient", "Priority gap", "ACCESS benchmark",
      "Next recommended action", "Draft approval"].map(label => node("th", "", label)))), body));
  const empty = node("p", "provider-empty", "No patients match this view.");
  const count = node("p", "provider-meta");
  count.setAttribute("role", "status");
  const detail = node("section", "provider-selected provider-stack");
  detail.setAttribute("aria-label", "Selected patient");
  const live = node("p", "app-sr-only");
  live.setAttribute("role", "status");
  const filters = ["Ranked worklist", "Needs approval", "Unverifiable"];
  const tabs = node("div", "provider-tabs");
  let activeFilter = 0;
  filters.forEach((label, i) => {
    const button = node("button", "", label);
    button.type = "button";
    button.setAttribute("aria-pressed", String(i === 0));
    button.addEventListener("click", () => {
      activeFilter = i;
      [...tabs.children].forEach((tab, j) => tab.setAttribute("aria-pressed", String(i === j)));
      updateList();
    });
    tabs.append(button);
  });
  search.addEventListener("input", updateList);
  const accessCards = Object.values(measures).filter(measure => measure.programs.access);
  const accessSummary = node("section", "provider-access-summary",
    node("div", "", node("h2", "", "CMS ACCESS benchmark"),
      node("p", "provider-meta", "Modeled outcomes only · not a payment determination")),
    ...accessCards.map(measure => {
      const perf = performance[measure.id];
      const source = measure.sources.find(url => url.includes("access-payments-amts-perf-targets"));
      return node("div", "provider-access-stat",
        link(measure.programs.access, source),
        node("strong", "", `${perf.met} / ${perf.denominator}`),
        node("small", "", `modeled met · ${perf.unverifiable} unverifiable`));
    }));

  main.replaceChildren(
    node("div", "provider-toolbar", search, badge("Synthetic demo")),
    pageHeader("Population health", "Clinician panel",
      `${data.patients_alive} patients · ${open} open gaps · ${worklist.length} on worklist`,
      node("div", "provider-badges",
        badge("Panel management · Not for time-critical decisions"),
        badge(`Measurement year ${payload.measurement_year}`))),
    accessSummary,
    node("section", "provider-queue", tabs, list, empty,
      node("div", "provider-queue-footer", count, node("span", "provider-meta", "Drafts only · nothing is sent"))),
    detail, live,
    node("details", "provider-performance", node("summary", "", "All measure performance"),
      node("div", "provider-scorecards", ...scorecards),
      missing ? node("p", "provider-meta",
        `${missing} unverifiable measure results due to missing data. Never counted as met.`) : null),
    node("footer", "provider-footer",
      section("Open gap value", node("div", "care-card provider-card",
          node("strong", "care-metric", `${dollars.format(econ.low_total_usd)}–${dollars.format(econ.high_total_usd)}`),
          node("p", "provider-meta", "Estimated range across published payer schedules"),
          facts(econ.per_measure.filter(value => value.available).map(value => [
            `${value.measure} · ${value.open_gaps} open`,
            node("span", "", link(dollars.format(value.low_usd), value.low_source),
              "–", link(dollars.format(value.high_usd), value.high_source), " / gap"),
          ])),
          ...econ.caveats.map(caveat => node("p", "provider-meta", caveat)))),
      section("Panel provenance",
        adjustment?.adjusted ? node("div", "provider-notice",
          node("h3", "", "Synthetic data notice"), node("p", "", adjustment.what),
          node("p", "", adjustment.why),
          facts([["Patients adjusted", String(adjustment.patients_adjusted)],
            ["Reproducible with seed", String(adjustment.seed)]])) : null,
        node("div", "care-card provider-card", node("p", "provider-meta", data.note),
          facts([["Data", link("Synthetic · Synthea", data.url)], ["Statuses", "Computed by rule"],
            ["Language model", payload.model_backend], ["Built", payload.generated]])))));

  function syncSelection(focus = false) {
    updateList();
    const id = selectedPatientId();
    if (id && Object.hasOwn(payload.patients, id)) {
      renderPatient(detail, payload, payload.patients[id], refreshApprovals);
      if (focus) detail.querySelector("h2").focus();
    } else {
      document.title = "Clinician panel · Tandem";
      detail.replaceChildren(node("h2", "", id ? "Patient not found" : "No patient selected"),
        node("p", "care-muted", id ? "This patient is not in the current panel." :
          "Patients with a care gap or missing result will appear here."));
    }
  }

  function selectedPatientId() {
    const match = location.pathname.match(/^\/provider\/patients\/([^/]+)\/?$/);
    return match ? decodeURIComponent(match[1]) : worklist[0]?.patient_id;
  }

  function updateList() {
    const query = search.value.trim().toLowerCase();
    const id = selectedPatientId();
    const rows = worklist.flatMap((item, i) => {
      if (activeFilter === 1 && !patientApprovals(payload.patients[item.patient_id])
        .some(({ key }) => !approvedSteps.has(key))) return [];
      if (activeFilter === 2 && !item.unverifiable_count) return [];
      const row = worklistItem(item, i, payload, () => refreshApprovals(item.patient_id));
      if (!row.dataset.search.includes(query)) return [];
      if (id === item.patient_id) {
        row.dataset.selected = "true";
        row.querySelector("a").setAttribute("aria-current", "true");
      }
      return [row];
    });
    body.replaceChildren(...rows);
    empty.hidden = rows.length > 0;
    count.textContent = `${rows.length} of ${worklist.length} ranked patients`;
  }

  function refreshApprovals(patientId) {
    const fromDetail = detail.contains(document.activeElement);
    live.textContent = "";
    syncSelection();
    const row = [...body.rows].find(item => item.dataset.patient === patientId);
    const next = fromDetail ? detail.querySelector(".provider-approve, h2") :
      row?.querySelector("button") ?? row?.querySelector("a") ?? search;
    next?.focus({ preventScroll: true });
    requestAnimationFrame(() => { live.textContent = "Approved for this demo only. No orders or messages were sent."; });
  }

  list.addEventListener("click", event => {
    const row = event.target.closest("a[data-patient]");
    if (!row || event.defaultPrevented || event.button !== 0 ||
      event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (location.pathname !== row.pathname) history.pushState(null, "", row.pathname);
    syncSelection(true);
  });
  window.addEventListener("popstate", () => syncSelection());
  syncSelection();
}

function measureResult(result, measure) {
  return node("article", "care-card provider-card",
    node("div", "provider-between", node("h4", "", measure.short_title),
      badge(statusLabels[result.status], result.status)),
    result.value != null ? node("div", "provider-observation", node("strong", "care-metric", result.value),
      result.observed_on ? node("span", "provider-meta", result.observed_on) : null) : null,
    node("p", "care-muted", result.reason),
    result.detail?.route_reason ? node("p", "provider-meta",
      node("strong", "", "Route: "), result.detail.route_reason) : null,
    facts([["Measure", programs(measure)], ["Type",
      measure.measure_type === "intermediate_outcome" ? "Outcome measure" : "Process measure"]]),
    sources(measure.sources));
}

function readings(patient, measure) {
  const systolic = patient.trends.systolic.slice(-6);
  if (systolic.length < 2) return null;
  const diastolic = new Map(patient.trends.diastolic.map(point => [point.date, point.value]));
  const { systolic_max, diastolic_max } = measure.params;
  return patientSection("Blood pressure on file", node("div", "care-card provider-card",
    facts(systolic.map(point => [point.date,
      `${Math.trunc(point.value)}/${diastolic.has(point.date) ? Math.trunc(diastolic.get(point.date)) : "—"} mmHg`])),
    node("p", "provider-meta", `Recorded values · ${programs(measure)} threshold ${systolic_max}/${diastolic_max} mmHg`)));
}

function planCard(patientId, action, measure, refresh) {
  const plan = action.fulfillment;
  const order = node("article", "care-card provider-card",
    node("div", "provider-between", node("h4", "", action.measure_title), badge("Draft · Clinician review", "unverifiable")),
    node("p", "", action.provider_action || action.clinical_reason));

  if (plan.steps.length) {
    const steps = node("ol", "provider-steps", ...plan.steps.map((step, index) => {
      const key = actionKey(patientId, action, step, index);
      const requiresApproval = step.status === "awaiting_clinician" && !approvedSteps.has(key);
      const status = approvedSteps.has(key) ? badge("Approved", "met")
        : requiresApproval ? approveButton("Approve", [key], refresh)
        : step.status === "ready_to_send" ? badge("Ready", "met") : badge("Blocked", "gap");
      if (requiresApproval) status.setAttribute("aria-label", `Approve ${step.label}`);
      return node("li", "", node("div", "provider-between",
        node("div", "provider-step-name", stepKinds[step.kind] ? badge(stepKinds[step.kind]) : null,
          node("strong", "", step.label)), status),
        node("p", "provider-meta", step.detail));
    }));
    order.append(steps, ...plan.notes.filter(note => !note.startsWith("Nothing is transmitted"))
      .map(note => node("p", "provider-meta", note)));
  }
  order.append(facts([["Satisfies", action.measure_title], ["Why ranked here", action.why]]),
    node("p", "provider-meta", programs(measure)), sources(action.sources));
  return order;
}

function listSection(title, values) {
  return values.length ? patientSection(title, node("div", "care-card provider-card",
    node("ul", "provider-list", ...values.map(value => node("li", "", value))))) : null;
}

function renderPatient(detail, payload, patient, refresh) {
  const measures = patient.measures.filter(result => result.status !== "not_eligible");
  const plans = patient.actions.filter(action => action.fulfillment);
  const approvals = patientApprovals(patient);
  const pending = approvals.filter(({ key }) => !approvedSteps.has(key));
  const benchmarks = patientBenchmarks(patient, payload.measures);
  const conditions = patient.conditions.filter(value => /diabet|hypertens|kidney|renal/i.test(value))
    .map(value => value.replace(" (disorder)", ""));
  const name = node("h2", "", patient.name);
  name.tabIndex = -1;
  document.title = `${patient.name} · Tandem clinician panel`;
  detail.replaceChildren(
    node("div", "provider-patient-header",
      node("div", "", node("p", "provider-kicker", "Patient detail"), name,
        node("p", "care-muted", `${patient.age} years · ${patient.sex}`)),
      link("Open visit prep", `/clinician/patients/${encodeURIComponent(patient.id)}/prep`,
        "care-button care-button--secondary")),
    patientSection("Recommended actions",
      node("div", "provider-between", node("p", "provider-meta",
        "Draft · Clinician review. Demo only; no orders or messages are sent."),
        pending.length ? approveButton(`Approve all (${pending.length})`, pending.map(({ key }) => key),
          () => refresh(patient.id)) : approvals.length ? badge("All drafts approved", "met") : null),
      ...(plans.length ? plans.map(action => planCard(patient.id, action, payload.measures[action.measure],
        () => refresh(patient.id))) : [node("p", "care-card", "No care plans to review.")])),
    patientSection("CMS ACCESS benchmark",
      node("p", "provider-meta", "Control-target distance reflects recorded values, not reimbursement eligibility. Approval does not change a benchmark."),
      ...(benchmarks.length ? benchmarks.map(([, measure, benchmark]) =>
        node("article", "care-card provider-card",
          node("div", "provider-between", node("h4", "", measure.short_title), node("strong", "", benchmark.label)),
          benchmark.source ? link("CMS ACCESS performance targets", benchmark.source) : sources(measure.sources)))
        : [node("p", "care-card", "No applicable benchmark in the panel data.")])),
    listSection("Plan adapted for", patient.context.reasons.map(reason =>
      reason.charAt(0).toUpperCase() + reason.slice(1))),
    patientSection("Measure status", ...(measures.length ? measures.map(result =>
      measureResult(result, payload.measures[result.measure_id])) :
      [node("p", "care-card", "No applicable measure results.")])),
    readings(patient, payload.measures.CBP),
    listSection("Relevant conditions", conditions));
}

async function start() {
  const response = await fetch("/api/panel");
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.error || "Panel data unavailable.");
  renderPanel(payload);
}

start().catch(error => {
  const message = node("p", "provider-notice",
    error.message.startsWith("Panel data unavailable") ? error.message :
      "Unable to load the clinician panel. Check the generated payload and reload.");
  message.setAttribute("role", "alert");
  main.replaceChildren(pageHeader("Population health", "Clinician panel"), message);
});
