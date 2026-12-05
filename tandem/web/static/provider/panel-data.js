// Provider adapter: loadPanel returns the panel plus accessSummary, benchmarks(patientId),
// recommendations(patientId), and demo-only approve(stepKeys). Replace the API here.
const accessUnits = { CBP: "mmHg", HBD: "percentage points", LDL: "mg/dL", WEIGHT: "BMI points" };

function accessSource(measure) {
  return measure.sources.find(url => url.includes("access-payments-amts-perf-targets"));
}

function cbpGap(result, measure) {
  if (result.status !== "gap") return null;
  const { systolic, diastolic } = result.detail ?? {};
  const { systolic_max: systolicMax, diastolic_max: diastolicMax } = measure.params;
  if (![systolic, diastolic, systolicMax, diastolicMax].every(Number.isFinite)) return null;
  const components = [
    ["Systolic", systolic, systolicMax], ["Diastolic", diastolic, diastolicMax],
  ];
  const [name, value, target] = components.reduce((binding, component) =>
    component[1] - component[2] > binding[1] - binding[2] ? component : binding);
  const distance = value - target;
  if (distance < 0) return null;
  const comparison = distance === 0 ? "at cutoff" : `${Number(distance.toFixed(2))} mmHg above target`;
  return `${name} ${comparison} (${value} vs <${target})`;
}

function accessBenchmark(result, measure) {
  const { detail, measure_id: id, status } = result;
  if (["not_eligible", "excluded"].includes(status)) return null;
  if (!measure.programs.access && !["CBP", "HBD"].includes(id)) return null;
  const distance = detail?.distance_to_target;
  const units = accessUnits[id] ?? "units";
  const label = Number.isFinite(distance) ? (distance > 0 ? `${distance} ${units} above control target`
    : distance === 0 ? "At control cutoff (target is below)" : `${-distance} ${units} below control target`)
    : measure.programs.access && status === "met" ? "Benchmark met in model"
    : "Unverifiable from available ACCESS data";
  return {
    id, label, name: id === "CBP" ? "CMS ACCESS systolic BP" : `CMS ACCESS · ${measure.programs.access ?? measure.short_title}`,
    source: accessSource(measure), available: Number.isFinite(distance) || Boolean(measure.programs.access && status === "met"),
    cbp: id === "CBP" ? cbpGap(result, measure) : null,
    cbpSource: id === "CBP" ? measure.sources.find(url => url.includes("healthplan.org/")) : null,
  };
}

export async function loadPanel() {
  const response = await fetch("/api/panel");
  const payload = await response.json();
  if (!response.ok) throw new Error(payload.error || "Panel data unavailable.");

  const approved = new Set();
  return {
    ...payload,
    accessSummary: Object.values(payload.measures).filter(measure => measure.programs.access).map(measure => ({
      name: measure.programs.access, source: accessSource(measure), ...payload.performance[measure.id],
    })),
    benchmarks(patientId) {
      return payload.patients[patientId].measures.map(result =>
        accessBenchmark(result, payload.measures[result.measure_id])).filter(Boolean);
    },
    recommendations(patientId) {
      const plans = payload.patients[patientId].actions.filter(action => action.fulfillment).map(action => {
        const { steps, notes } = action.fulfillment;
        return {
          ...action, notes: notes.filter(note => !note.startsWith("Nothing is transmitted")),
          steps: steps.map((step, index) => {
            const key = JSON.stringify([patientId, action.measure, step.kind, step.label, index]);
            const status = step.status === "awaiting_clinician"
              ? approved.has(key) ? "approved" : "pending"
              : step.status === "ready_to_send" ? "ready" : "blocked";
            return { ...step, key, status };
          }),
        };
      });
      const reviewable = plans.flatMap(plan => plan.steps).filter(step => ["pending", "approved"].includes(step.status));
      return { plans, pending: reviewable.filter(step => step.status === "pending"), hasDrafts: reviewable.length > 0 };
    },
    approve(keys) {
      keys.forEach(key => approved.add(key));
    },
  };
}
