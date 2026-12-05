(() => {
  const container = document.querySelector("#app-nav, [data-clinician-nav]");
  if (!container) return;
  const header = document.createElement("header");
  header.className = "app-header";
  header.innerHTML = `
    <a class="app-skip" href="#main">Skip to content</a>
    <div class="app-header-inner">
      <a class="app-brand" href="/clinician">Tandem</a>
      <nav aria-label="Clinician workspace">
        <a href="/provider">Panel</a>
        <a href="/clinician">Visit prep</a>
      </nav>
      <span class="app-demo">Synthetic demo</span>
    </div>`;
  const active = location.pathname.startsWith("/provider") ? "/provider" : "/clinician";
  header.querySelector(`nav a[href="${active}"]`).setAttribute("aria-current", "page");
  container.replaceChildren(header);
})();
