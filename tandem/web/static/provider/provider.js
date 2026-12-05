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

function worklistItem(item, index, measure) {
  const demographics = [item.age, item.sex === "male" ? "M" : item.sex === "female" ? "F" : null]
    .filter(value => value != null).join(" · ");
  const row = link("", patientPath(item.patient_id), `provider-row ${item.top_status}`);
  row.dataset.patient = item.patient_id;
  row.append(node("span", "provider-rank", String(index + 1)),
    node("div", "provider-row-body",
      node("div", "provider-between",
        node("h3", "", item.name), node("span", "provider-meta", demographics)),
      node("p", "care-muted", item.reason),
      node("div", "provider-badges",
        badge(`${measure.short_title} · ${statusLabels[item.top_status]}`, item.top_status),
        item.value ? badge(item.value) : null,
        item.route_label ? badge(item.route_label) : null,
        item.open_count > 1 ? badge(`+${item.open_count - 1} more`) : null)),
    node("span", "provider-arrow", "›"));
  row.lastChild.setAttribute("aria-hidden", "true");
  return node("li", "", row);
}

function renderPanel(payload) {
  const { data_source: data, economics: econ, measures, performance, worklist } = payload;
  const open = Object.values(econ.gaps_by_measure).reduce((sum, count) => sum + count, 0);
  const missing = Object.values(performance).reduce((sum, perf) => sum + perf.unverifiable, 0);
  const scorecards = Object.values(measures)
    .sort((a, b) => Number(b.high_priority) - Number(a.high_priority) || a.id.localeCompare(b.id))
    .map(measure => performanceCard(measure, performance[measure.id]));
  const adjustment = data.adjustments;
  const patientLinks = worklist.map((item, i) => worklistItem(item, i, measures[item.top_measure]));
  const list = worklist.length ? node("div", "provider-list-scroll",
    node("ol", "provider-worklist", ...patientLinks)) :
    node("p", "care-card", "No open or unverifiable care gaps to review.");
  const detail = node("section", "provider-selected provider-stack");
  detail.setAttribute("aria-label", "Selected patient");

  main.replaceChildren(
    pageHeader("Population health", "Clinician panel",
      `${data.patients_alive} patients · ${open} open gaps · ${worklist.length} on worklist`,
      node("div", "provider-badges",
        badge("Panel management · Not for time-critical decisions"),
        badge(`Measurement year ${payload.measurement_year}`))),
    section("Measure performance", node("div", "provider-scorecards", ...scorecards),
      missing ? node("p", "provider-meta",
        `${missing} unverifiable measure results due to missing data. Never counted as met.`) : null),
    node("div", "provider-workspace",
      node("aside", "provider-queue", section("Ranked worklist", list)), detail),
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
    const match = location.pathname.match(/^\/provider\/patients\/([^/]+)\/?$/);
    const id = match ? decodeURIComponent(match[1]) : worklist[0]?.patient_id;
    for (const row of main.querySelectorAll(".provider-row")) {
      if (row.dataset.patient === id) row.setAttribute("aria-current", "true");
      else row.removeAttribute("aria-current");
    }
    if (id && Object.hasOwn(payload.patients, id)) {
      renderPatient(detail, payload, payload.patients[id]);
      if (focus) detail.querySelector("h2").focus();
    } else {
      document.title = "Clinician panel · Tandem";
      detail.replaceChildren(node("h2", "", id ? "Patient not found" : "No patient selected"),
        node("p", "care-muted", id ? "This patient is not in the current panel." :
          "Patients with a care gap or missing result will appear here."));
    }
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

function planCard(patientId, action, measure) {
  const plan = action.fulfillment;
  const order = node("article", "care-card provider-card",
    node("div", "provider-between", node("h4", "", action.measure_title), badge("Draft · Clinician review", "unverifiable")),
    node("p", "", action.provider_action || action.clinical_reason));

  if (plan.steps.length) {
    const pending = [];
    const steps = node("ol", "provider-steps", ...plan.steps.map(step => {
      const key = JSON.stringify([patientId, action.measure, step.kind, step.label]);
      const requiresApproval = step.status === "awaiting_clinician" && !approvedSteps.has(key);
      const status = approvedSteps.has(key) ? badge("Approved", "met")
        : requiresApproval ? badge("Needs sign-off", "unverifiable")
        : step.status === "ready_to_send" ? badge("Ready", "met") : badge("Blocked", "gap");
      if (requiresApproval) pending.push({key, status});
      return node("li", "", node("div", "provider-between",
        node("div", "provider-step-name", stepKinds[step.kind] ? badge(stepKinds[step.kind]) : null,
          node("strong", "", step.label)), status),
        node("p", "provider-meta", step.detail));
    }));
    const isApproved = plan.steps.some(step => step.status === "awaiting_clinician") && !pending.length;
    const approval = pending.length || isApproved ? node("button", "care-button", isApproved
      ? "Approved" : `Approve ${pending.length} step${pending.length === 1 ? "" : "s"}`) : null;
    const notice = node("p", "provider-meta", isApproved
      ? "Approved for this demo only. No orders or messages were sent."
      : "Demo only. No orders or messages are sent.");
    notice.setAttribute("role", "status");
    if (approval) {
      approval.type = "button";
      approval.disabled = isApproved;
      approval.addEventListener("click", () => {
        for (const {key, status} of pending) {
          approvedSteps.add(key);
          status.textContent = "Approved";
          status.classList.replace("unverifiable", "met");
        }
        approval.textContent = "Approved";
        approval.disabled = true;
        notice.textContent = "Approved for this demo only. No orders or messages were sent.";
      });
    }
    order.append(steps, ...plan.notes.filter(note => !note.startsWith("Nothing is transmitted"))
      .map(note => node("p", "provider-meta", note)), ...[approval, notice].filter(Boolean));
  }
  order.append(facts([["Satisfies", action.measure_title], ["Why ranked here", action.why]]),
    node("p", "provider-meta", programs(measure)), sources(action.sources));
  return order;
}

function listSection(title, values) {
  return values.length ? patientSection(title, node("div", "care-card provider-card",
    node("ul", "provider-list", ...values.map(value => node("li", "", value))))) : null;
}

function renderPatient(detail, payload, patient) {
  const measures = patient.measures.filter(result => result.status !== "not_eligible");
  const plans = patient.actions.filter(action => action.fulfillment);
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
    listSection("Plan adapted for", patient.context.reasons.map(reason =>
      reason.charAt(0).toUpperCase() + reason.slice(1))),
    patientSection("Measure status", ...(measures.length ? measures.map(result =>
      measureResult(result, payload.measures[result.measure_id])) :
      [node("p", "care-card", "No applicable measure results.")])),
    readings(patient, payload.measures.CBP),
    patientSection("Draft care plans", ...(plans.length ? plans.map(action =>
      planCard(patient.id, action, payload.measures[action.measure])) :
      [node("p", "care-card", "No care plans to review.")])),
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
