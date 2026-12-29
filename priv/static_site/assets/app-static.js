(() => {
  const THEME_KEY = "hjosugi-hub-theme";
  const CRT_KEY = "hjosugi-hub-crt";
  const root = document.documentElement;
  const body = document.body;
  const themeToggle = document.getElementById("theme-toggle");
  const crtToggle = document.getElementById("crt-toggle");

  function getStored(key) {
    try {
      return localStorage.getItem(key);
    } catch {
      return null;
    }
  }

  function setStored(key, value) {
    try {
      localStorage.setItem(key, value);
    } catch {
      // Theme switching should still work even when storage is unavailable.
    }
  }

  function applyTheme(value) {
    const theme = value === "light" ? "light" : "dark";
    root.dataset.theme = theme;

    if (themeToggle) {
      themeToggle.textContent = theme === "light" ? "☀" : "☾";
      themeToggle.setAttribute("aria-pressed", String(theme === "light"));
      themeToggle.setAttribute("aria-label", `Switch to ${theme === "light" ? "dark" : "light"} theme`);
      themeToggle.setAttribute("title", `theme:${theme}`);
    }
  }

  function applyCrt(value) {
    const off = value === "off";
    body.classList.toggle("crt-off", off);

    if (crtToggle) {
      crtToggle.textContent = off ? "crt:off" : "crt:on";
      crtToggle.setAttribute("aria-pressed", String(!off));
    }
  }

  // The header and the search form stick to the top, one below the other. Their
  // heights change with the text size and with how the links wrap. When they
  // would cover too much of the screen, they scroll away with the page instead.
  const MAX_STICKY_SHARE = 0.4;
  const stickyParts = [
    { node: document.querySelector(".site-header"), property: "--header-height" },
    { node: document.querySelector(".search-form"), property: "--search-height" },
  ].filter(({ node }) => node);

  function placeStickyParts() {
    const heights = stickyParts.map(({ node }) => node.offsetHeight);
    const total = heights.reduce((sum, height) => sum + height, 0);
    const tooTall = total > window.innerHeight * MAX_STICKY_SHARE;

    root.classList.toggle("no-sticky", tooTall);
    stickyParts.forEach(({ property }, i) => {
      root.style.setProperty(property, `${tooTall ? 0 : heights[i]}px`);
    });
  }

  const stickyObserver = new ResizeObserver(placeStickyParts);
  stickyParts.forEach(({ node }) => stickyObserver.observe(node));
  window.addEventListener("resize", placeStickyParts);

  applyTheme(getStored(THEME_KEY));
  applyCrt(getStored(CRT_KEY));

  themeToggle?.addEventListener("click", () => {
    const next = root.dataset.theme === "light" ? "dark" : "light";
    applyTheme(next);
    setStored(THEME_KEY, next);
  });

  crtToggle?.addEventListener("click", () => {
    const next = body.classList.contains("crt-off") ? "on" : "off";
    applyCrt(next);
    setStored(CRT_KEY, next);
  });

  document.addEventListener("keydown", (event) => {
    const target = event.target;
    const typing = target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement || target instanceof HTMLSelectElement;
    if (event.key === "/" && !typing) {
      const search = document.getElementById("radar-search");
      if (search) {
        event.preventDefault();
        search.focus();
      }
    }
  });
})();
