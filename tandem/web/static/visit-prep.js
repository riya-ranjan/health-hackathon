(() => {
  "use strict";
  const main = document.querySelector("#prep-content");
  const search = document.querySelector(".ehr-search");
  const page = location.pathname.match(/^\/clinician\/patients\/([^/]+)\/prep\/?$/);
  const patientId = page ? decodeURIComponent(page[1]) : null;
  const query = new URLSearchParams(location.search);
  if (!patientId) search.value = query.get("search") ?? "";
  let period = [7, 30, 90].includes(Number(query.get("period"))) ? Number(query.get("period")) : 30;
  const visitId = query.get("appointmentId");
  let lastRender = "", requestId = 0;
  const draftNotes = new Map();
  const metrics = {
    bp: "Blood pressure", activity: "Physical activity", medication: "Medication adherence",
    symptom: "Patient-reported symptoms", nutrition: "Nutrition", sleep: "Sleep",
    lifestyle: "Lifestyle changes", mood: "Mood",
  };

  function el(tag, className, ...content) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    node.append(...content.flat().filter(value => value != null));
    return node;
  }
  const text = value => el("p", "prep-text", value);
  const meta = value => el("p", "prep-meta", value);
  const badge = (value, tone) => el("span", "prep-badge" + (tone ? " prep-badge-" + tone : ""), value);
  function link(label, href, css) {
    const a = el("a", css, label);
    a.href = href;
    return a;
  }
  function card(title, ...nodes) {
    return el("section", "care-card prep-stack", el("h2", "prep-card-title", title), ...nodes);
  }
  async function json(path, options) {
    const response = await fetch(path, options);
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || "Could not load data.");
    return data;
  }
  function when(value) {
    if (!value) return "Not recorded";
    if (/^\d{4}-\d{2}-\d{2}$/.test(value)) return value + " (date only)";
    return new Date(value).toLocaleString("en-US", {dateStyle: "medium", timeStyle: "short", timeZone: "UTC"}) + " UTC";
  }
  function appointmentTime(appointment) {
    return new Intl.DateTimeFormat("en-US", {
      weekday: "short", month: "short", day: "numeric", hour: "numeric", minute: "2-digit",
      timeZone: appointment.timezone, timeZoneName: "short",
    }).format(new Date(appointment.startAt));
  }
  const statusLabel = status => status[0].toUpperCase() + status.slice(1);
  function visitUrl(id, appointmentId) {
    return "/clinician/patients/" + encodeURIComponent(id) + "/prep"
      + (appointmentId ? "?" + new URLSearchParams({appointmentId}) : "");
  }
  function queue(appointments, patients) {
    const byId = new Map(patients.map(patient => [patient.id, patient]));
    const tbody = el("tbody");
    const count = meta("");
    count.setAttribute("role", "status");
    const empty = el("p", "prep-empty", appointments.length
      ? "No appointments match your search."
      : "No upcoming appointments. Schedule a mock visit in the iPhone app.");
    const rows = appointments.map(appointment => {
      const patient = byId.get(appointment.patientId);
      const name = patient?.name ?? "Unknown patient";
      const time = appointmentTime(appointment);
      const href = visitUrl(appointment.patientId, appointment.id);
      const row = el("tr", "",
        el("td", "", link(name, href, "prep-patient-link"), patient ? meta("Age " + patient.age) : null),
        el("td", "", time, meta(appointment.providerName)),
        el("td", "", statusLabel(appointment.visitType) + " · " + statusLabel(appointment.status),
          meta(appointment.source === "mock_seed" ? "Mock appointment" : "iOS mock scheduling")),
        el("td", "", reviewBadge(appointment.clinicianReviewStatus)),
        el("td", "", link("Open visit prep", href, "care-button care-button--secondary")));
      return { row, text: [name, time, appointment.providerName, appointment.visitType, appointment.status].join(" ").toLowerCase() };
    });
    const table = el("table", "ehr-table prep-queue-table",
      el("thead", "", el("tr", "", ["Patient", "Appointment", "Visit", "Review", "Action"].map(label => el("th", "", label)))),
      tbody);
    search.oninput = () => {
      const term = search.value.trim().toLowerCase();
      const visible = rows.filter(item => item.text.includes(term));
      tbody.replaceChildren(...visible.map(item => item.row));
      empty.hidden = visible.length > 0;
      table.hidden = !visible.length;
      count.textContent = visible.length + " of " + rows.length + " upcoming appointments";
    };
    search.oninput();
    return el("div", "prep-page",
      el("section", "", el("p", "prep-kicker", "Clinician workspace"),
        el("h1", "prep-title", "Appointment prep queue")),
      el("section", "prep-queue", el("h2", "prep-queue-heading", "Upcoming appointments"),
        el("div", "prep-table-scroll", table), empty, el("div", "prep-queue-footer", count)));
  }

  function reviewBadge(status) {
    return status === "reviewed" ? badge("Reviewed", "success") : badge("Not reviewed");
  }
  function reviewControl(brief) {
    let reviewed = brief.clinicianReviewStatus === "reviewed";
    const button = el("button", "care-button", reviewed ? "Undo review" : "Mark reviewed");
    button.type = "button";
    const status = meta(reviewed ? "Reviewed · demo only" : "Not reviewed");
    status.setAttribute("role", "status");
    button.addEventListener("click", async () => {
      button.disabled = true;
      try {
        const result = await json("/api/brief/" + encodeURIComponent(patientId) + "/review", {
          method: "POST", headers: {"Content-Type": "application/json"},
          body: JSON.stringify({appointmentId: brief.appointmentId, reviewed: !reviewed}),
        });
        reviewed = result.clinicianReviewStatus === "reviewed";
        button.textContent = reviewed ? "Undo review" : "Mark reviewed";
        status.textContent = reviewed ? "Reviewed · demo only" : "Not reviewed";
      } catch (error) {
        status.textContent = error.message;
      } finally {
        button.disabled = false;
      }
    });
    return el("div", "prep-review", button, status);
  }

  function filter() {
    const options = [7, 30, 90].map(days => {
      const input = el("input");
      Object.assign(input, {type: "radio", name: "period", checked: period === days, value: days});
      input.addEventListener("change", () => {
        period = days;
        query.set("period", days);
        history.replaceState(null, "", "?" + query);
        refresh({focusPeriod: days});
      });
      return el("label", "prep-option", input, days + " days");
    });
    return el("fieldset", "prep-filter", el("legend", "", "Observation window"), options);
  }

  function priorities(brief) {
    const rows = brief.reviewPriorities.map(item => {
      const detail = el("details", "prep-detail", el("summary", "", "Measure evidence and references"),
        text(item.reason),
        item.sources.filter(source => /^https?:\/\//i.test(source))
          .map((source, index) => el("p", "prep-text", link("Measure source " + (index + 1), source))));
      const programs = Object.entries(item.programs).filter(([, id]) => id)
        .map(([program, id]) => (program === "ecqm" ? "" : program.toUpperCase() + " ") + id).join(" · ");
      return el("article", "prep-issue",
        el("div", "prep-row", el("h3", "prep-card-title", item.title),
          badge(item.status === "gap" ? "Open measure gap" : "Unverifiable", "warning")),
        meta(programs || item.id), text(item.reason), detail);
    });
    const escalations = brief.coaching?.escalations ?? [];
    const flagged = brief.metrics.filter(item => item.flag === "escalate").map(item =>
      el("div", "prep-issue", badge(coachFlag(item.integrationSource, "flag"), "warning"),
        text(item.context || metrics[item.metric]), meta(when(item.observedAt)),
        link("Open flagged observation", observationHref(item.id))));
    const coachReview = escalations.length || flagged.length
      ? el("div", "prep-card-note",
          escalations.length ? el("ul", "", escalations.map(item =>
            el("li", "", badge(coachFlag(item.source, "escalation"), "warning"),
              text(item.reason), meta(when(item.recorded_at))))) : null,
          flagged.length ? el("details", "prep-detail", el("summary", "",
            "Flagged observations (" + flagged.length + ")"), flagged) : null)
      : null;
    return card("Clinical review priorities",
      coachReview,
      rows.length ? rows : meta("No open or unverifiable quality measures in this snapshot."),
      meta("Review with the patient. These are not diagnoses, urgent alerts, or treatment instructions."));
  }

  function questionnaire(appointment, observations) {
    const q = appointment?.questionnaire;
    if (!q) return card("Pre-visit questionnaire", meta("No questionnaire submitted."));
    const redFlags = q.redFlags?.length
      ? el("div", "prep-card-note prep-stack", badge("Patient-reported flags · review", "warning"),
          el("ul", "", q.redFlags.map(flag => el("li", "", flag))))
      : meta("No flags reported in this questionnaire.");
    const linked = observations.filter(item =>
      q.observationIds?.some(id => id === item.id || item.supportingObservationIds?.includes(id)));
    return card("Pre-visit questionnaire",
      meta("Patient report · Submitted " + when(q.submittedAt)), redFlags,
      el("div", "", el("strong", "", "Chief concern"), text(q.chiefConcern || "Not provided")),
      el("div", "", el("strong", "", "Questions for the clinician"), text(q.questionsForClinician || "Not provided")),
      linked.map(item => link("Open " + metrics[item.metric].toLowerCase() + " observation", observationHref(item.id))));
  }

  function coachFlag(source, kind) {
    if (source === "patient_report") return "Patient review request · verify";
    return source === "ai_coach_openai"
      ? "AI " + kind + " (ChatGPT) · verify"
      : "Mock AI " + kind + " · verify";
  }
  function source(item) {
    if (item.coaching) return item.integrationSource === "ai_coach_openai"
      ? "Patient report via AI coach (ChatGPT)" : "Patient report via mock AI coach";
    if (item.source === "clinician") return "Clinic · EHR";
    if (item.source === "device") return "Home · device";
    if (item.source === "patient_report") return "Home · patient report";
    return "Unknown source · unverifiable";
  }
  function value(item) {
    const val = item.value;
    if (item.metric === "bp") {
      return "Systolic " + (val?.systolic ?? "missing") + " · Diastolic " + (val?.diastolic ?? "missing") + " mmHg";
    }
    if (val == null) return null;
    if (typeof val === "object") return Object.values(val).filter(part => part != null).join(" · ");
    return String(val) + (item.unit ? " " + item.unit : "");
  }
  function hasReading(item) {
    if (item.metric === "bp") return item.value?.systolic != null || item.value?.diastolic != null;
    return item.value != null || (["medication", "symptom", "nutrition", "lifestyle", "mood"].includes(item.metric)
      && Boolean(item.context));
  }
  function observationHref(id) { return "#observation-" + encodeURIComponent(id); }
  function reading(item) {
    const observed = meta("Observed " + when(item.observedAt) + " · Recorded " + when(item.recordedAt));
    const node = el("div", "prep-reading",
      el("div", "prep-row", badge(source(item)),
        item.integrationSource === "mock_seed" ? badge("Mock sample") : null,
        item.confirmationStatus !== "confirmed" ? badge("Unconfirmed · verify", "warning") : null,
        item.flag === "watch" ? badge(coachFlag(item.integrationSource, "watch flag"), "warning") : null),
      observed,
      text(value(item) ?? (hasReading(item) ? "Narrative report" : "Value not recorded")),
      item.context ? text(item.context === "pre_visit_questionnaire" ? "Pre-visit questionnaire" : item.context) : null,
      meta("Observation ID: " + (item.supportingObservationIds ?? [item.id]).join(", ")
        + (item.messageRef ? " · Reference: " + item.messageRef : "")));
    node.id = "observation-" + item.id;
    node.tabIndex = -1;
    return node;
  }

  function chart(rows, lines, unit, title) {
    const pointsByLine = lines.map(line => ({
      ...line,
      samples: rows.filter(item => line.unconfirmed
        ? item.confirmationStatus === "unconfirmed" : item.confirmationStatus === "confirmed")
        .map(item => [Date.parse(item.observedAt), line.value(item)])
        .filter(([at, number]) => Number.isFinite(at) && Number.isFinite(number))
        .sort(([a], [b]) => a - b),
    })).filter(line => line.samples.length);
    const flat = pointsByLine.flatMap(line => line.samples);
    if (new Set(flat.map(([at]) => at)).size < 2) return null;
    const svgNS = "http://www.w3.org/2000/svg";
    function svg(tag, attributes, content) {
      const node = document.createElementNS(svgNS, tag);
      Object.entries(attributes).forEach(([key, value]) => node.setAttribute(key, value));
      if (content != null) node.textContent = content;
      return node;
    }
    const minTime = Math.min(...flat.map(([at]) => at));
    const maxTime = Math.max(...flat.map(([at]) => at));
    const low = Math.floor(Math.min(...flat.map(([, number]) => number)) / 5) * 5;
    const high = Math.max(low + 5, Math.ceil(Math.max(...flat.map(([, number]) => number)) / 5) * 5);
    const x = at => 45 + (at - minTime) / (maxTime - minTime) * 350;
    const y = number => 104 - (number - low) / (high - low) * 79;
    const image = svg("svg", {viewBox: "0 0 440 136", role: "img", "aria-label": title + ". Exact values are in supporting observations."});
    image.append(svg("text", {x: 4, y: 12}, unit));
    [low, high].forEach(mark => image.append(
      svg("line", {x1: 42, x2: 402, y1: y(mark), y2: y(mark)}),
      svg("text", {x: 38, y: y(mark) + 4, "text-anchor": "end"}, mark)));
    const formatDate = at => new Date(at).toLocaleDateString("en-US", {month: "short", day: "numeric", timeZone: "UTC"});
    image.append(svg("text", {x: 45, y: 128}, formatDate(minTime)),
      svg("text", {x: 395, y: 128, "text-anchor": "end"}, formatDate(maxTime)));
    pointsByLine.forEach(({samples, shape, color, unconfirmed}) => {
      if (!unconfirmed) image.append(svg("polyline", {
        points: samples.map(([at, number]) => x(at) + "," + y(number)).join(" "),
        stroke: color, "stroke-dasharray": shape === "square" ? "5 4" : "",
      }));
      samples.forEach(([at, number]) => image.append(shape === "square"
        ? svg("rect", {x: x(at) - 3, y: y(number) - 3, width: 6, height: 6, fill: color})
        : svg("circle", {cx: x(at), cy: y(number), r: 3, fill: color})));
    });
    return el("figure", "prep-chart", image,
      el("figcaption", "prep-meta", pointsByLine.map(line => line.label).join(" · ")));
  }

  function metricCard(brief, metric) {
    const rows = brief.metrics.filter(item => item.metric === metric);
    const missing = brief.missingData.includes(metric);
    const outside = brief.lastOutsideWindow.filter(item => item.metric === metric);
    const grouped = new Map();
    for (const item of rows) {
      const label = source(item);
      if (!grouped.has(label)) grouped.set(label, []);
      grouped.get(label).push(item);
    }
    if (metric === "bp") {
      for (const label of ["Clinic · EHR", "Home · device", "Home · patient report"]) {
        if (!grouped.has(label)) grouped.set(label, []);
      }
    }
    const sections = Array.from(grouped, ([label, list]) => {
      const first = list.find(hasReading);
      let displayValue = first ? value(first) ?? first.context : null;
      let graph = null, doseCounts = null;
      if (metric === "bp") {
        if (first && label === "Clinic · EHR") {
          const sameDay = list.filter(item => item.observedAt === first.observedAt);
          const component = field => {
            const numbers = sameDay.map(item => item.value?.[field]).filter(Number.isFinite);
            if (!numbers.length) return "missing";
            const low = Math.min(...numbers), high = Math.max(...numbers);
            return low === high ? low : low + "–" + high;
          };
          displayValue = "Systolic " + component("systolic") + " · Diastolic " + component("diastolic") + " mmHg";
        }
        graph = chart(list, [
          {value: item => item.value?.systolic, label: "Confirmed systolic (circles)", color: "var(--color-primary)"},
          {value: item => item.value?.diastolic, label: "Confirmed diastolic (squares)", shape: "square", color: "var(--color-text-muted)"},
        ], "mmHg", "Blood pressure from " + label);
      } else if (metric === "activity") {
        graph = chart(list.filter(item => item.unit === "min"), [
          {value: item => item.value, label: "Confirmed activity (circles)", color: "var(--color-primary)"},
          {value: item => item.value, label: "Unconfirmed activity reports (squares)", shape: "square",
            color: "var(--color-text-muted)", unconfirmed: true},
        ], "min", "Physical activity minutes from " + label);
      } else if (metric === "medication") {
        const reported = list.map(item => typeof item.value === "string" ? item.value : item.value?.status);
        const counts = ["taken", "missed", "unknown"].map(status => [status, reported.filter(value => value === status).length]);
        const summary = counts.filter(([, count]) => count > 0).map(([status, count]) => count + " " + status);
        if (summary.length) doseCounts = text("Reported in this window: " + summary.join(" · "));
      }
      return el("div", "prep-metric-source", el("strong", "", label),
        first ? el("p", "prep-metric-values", displayValue) : meta("No usable data in this window."),
        first ? meta(when(first.observedAt) + (first.confirmationStatus !== "confirmed" ? " · Unconfirmed" : "")
          + (first.integrationSource === "mock_seed" ? " · Mock sample" : "")) : null,
        graph,
        doseCounts,
        list.length ? el("details", "prep-detail",
          el("summary", "", "Supporting observations (" + list.length + ")"), list.map(reading)) : null);
    });
    const outsideWindow = outside.filter(item => !rows.some(row => source(row) === source(item) && hasReading(row)));
    return card(metrics[metric],
      missing ? badge("No data in this window") : null,
      metric === "bp" ? meta("Components are shown as recorded, with no pairing across sources or dates. Measure scoring is separate.") : null,
      metric === "medication" ? meta("Dose reports, not a verified adherence rate.") : null,
      sections,
      outsideWindow.length ? el("details", "prep-detail", el("summary", "", "Last records outside this window"),
        outsideWindow.map(item => el("div", "", badge(item.stale ? "Stale · 90 days or older" : "Outside selected window"), reading(item)))) : null);
  }

  function coaching(brief) {
    const session = brief.coaching;
    const coachSources = session?.coachSources ?? [session?.source];
    const hasChatGPT = coachSources.includes("ai_coach_openai");
    const hasMock = coachSources.some(source => source === "ai_coach_mock" || source === "mock_seed");
    const citations = (session?.linkedObservationIds ?? []).filter(id => brief.citedObservationIds.includes(id));
    const draft = card("AI coaching insights",
      brief.aiDraftSummary ? el("div", "prep-stack prep-card-note",
        el("div", "prep-row", badge("AI-generated draft"),
          hasChatGPT ? badge("Includes ChatGPT check-ins") : null,
          hasMock ? badge("Includes mock check-ins") : null),
        text(brief.aiDraftSummary), meta("Updated " + when(session.updatedAt) + " · Verify against patient reports."),
        citations.length ? el("details", "prep-detail",
          el("summary", "", "Supporting observations (" + citations.length + ")"),
          el("ul", "", citations.map(id => {
            const item = brief.metrics.find(row => row.id === id);
            return el("li", "", link(metrics[item.metric] + " · " + when(item.observedAt), observationHref(id)));
          }))) : meta("No linked observations in this window.")) : meta("No coaching summary yet."));
    const goals = card("Care-plan goals",
      meta("No clinician-approved care plan connected."),
      (session?.goals ?? []).map(goal => el("div", "prep-issue", badge("Coaching goal · not clinician-approved"),
        text(goal.category + ": " + (goal.target ?? "Target not set")),
        meta(goal.progress == null ? "No progress recorded" : "Progress: " + goal.progress))));
    return [draft, goals];
  }

  function clinicianNotes(brief) {
    const key = brief.appointmentId ?? brief.patientId;
    const area = el("textarea", "prep-draft");
    area.id = "clinician-notes";
    area.value = draftNotes.get(key) ?? "";
    area.addEventListener("input", () => draftNotes.set(key, area.value));
    const label = el("label", "", "Draft visit notes");
    label.htmlFor = area.id;
    return card("Clinician notes", meta("Temporary in this tab only. Not sent to an EHR."), label, area);
  }

  function briefPage(brief) {
    const appointment = brief.appointment;
    return el("div", "prep-page",
      el("div", "prep-split", el("div", "prep-stack",
        link("← Appointment queue", "/clinician"),
        el("div", "", el("p", "prep-kicker", "Pre-visit brief"),
          el("h1", "prep-title", brief.patient.name),
          meta("Age " + brief.patient.age + " · Snapshot through " + brief.generatedAt)),
        appointment
          ? el("div", "", text(appointmentTime(appointment) + " · " + appointment.providerName),
            meta(appointment.source === "mock_seed" ? "Mock virtual visit" : "Virtual visit · iOS mock scheduling"))
          : meta("No upcoming appointment on file.")),
        reviewControl(brief)),
      filter(),
      el("div", "prep-two", priorities(brief), questionnaire(appointment, brief.metrics)),
      el("section", "prep-stack", el("h2", "prep-section-title", "Longitudinal observations"),
        meta("Missing data is not zero. Recorded reports and AI coach drafts are shown separately."),
        el("div", "prep-two", metricCard(brief, "bp"),
          el("div", "prep-stack", metricCard(brief, "activity"), metricCard(brief, "medication"),
            metricCard(brief, "symptom"))),
        el("div", "prep-two", ["lifestyle", "nutrition", "sleep", "mood"].map(metric => metricCard(brief, metric)))),
      el("div", "prep-two", coaching(brief)), clinicianNotes(brief));
  }

  main.addEventListener("click", event => {
    const anchor = event.target.closest('a[href^="#observation-"]');
    if (!anchor) return;
    const target = document.getElementById(decodeURIComponent(anchor.hash.slice(1)));
    if (!target) return;
    let details = target.closest("details");
    while (details) {
      details.open = true;
      details = details.parentElement.closest("details");
    }
    target.focus({preventScroll: true});
  });

  async function refresh({poll = false, focusPeriod} = {}) {
    if (poll && (main.contains(document.activeElement) || document.activeElement === search)) return;
    const expected = ++requestId;
    try {
      const params = new URLSearchParams({period});
      if (visitId) params.set("appointmentId", visitId);
      const data = patientId
        ? await json("/api/brief/" + encodeURIComponent(patientId) + "?" + params)
        : await Promise.all([json("/api/appointments?upcoming=1"), json("/api/patients")]);
      const snapshot = JSON.stringify(data);
      if (expected !== requestId || (poll && (snapshot === lastRender || main.contains(document.activeElement)
        || document.activeElement === search))) return;
      lastRender = snapshot;
      main.replaceChildren(patientId ? briefPage(data) : queue(...data));
      if (patientId) document.title = data.patient.name + " · Visit prep · Tandem";
      if (focusPeriod) main.querySelector('input[value="' + focusPeriod + '"]').focus();
    } catch (error) {
      if (expected !== requestId || (poll && lastRender)) return;
      const alert = text(error.message);
      alert.setAttribute("role", "alert");
      main.replaceChildren(card("Visit prep unavailable", alert, link("Return to appointment queue", "/clinician")));
    }
  }
  refresh();
  setInterval(() => refresh({poll: true}), 5000);
})();
