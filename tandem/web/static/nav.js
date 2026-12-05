(() => {
  const sidebar = document.querySelector("[data-ehr-sidebar]");
  if (!sidebar) return;
  sidebar.innerHTML = `
    <a class="ehr-brand" href="/provider"><span aria-hidden="true">+</span> Tandem</a>
    <p class="ehr-side-label">WORKSPACE</p>
    <nav aria-label="Clinician workspace">
      <a href="/provider"><span aria-hidden="true">▦</span> Panel</a>
      <a href="/clinician"><span aria-hidden="true">▤</span> Visit prep</a>
    </nav>
    <div class="ehr-profile"><span aria-hidden="true">MC</span><div><strong>Dr. Maya Chen</strong><small>Demo clinician</small></div></div>`;
  const active = location.pathname.startsWith("/provider") ? "/provider" : "/clinician";
  sidebar.querySelector(`nav a[href="${active}"]`).setAttribute("aria-current", "page");
  const demo = document.querySelector("[data-ehr-demo]");
  demo.innerHTML = '<summary>Synthetic demo</summary><p>Panel management · not for time-critical decisions.</p>';
})();
