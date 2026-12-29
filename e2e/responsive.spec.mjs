import { test, expect } from "@playwright/test";
import { mkdir } from "node:fs/promises";
import { join } from "node:path";

// Capture the design deterministically: reduced motion stops the CRT flicker,
// the caret blink, and the wandering mascot. Set it per page so it applies
// before the scripts run.
test.beforeEach(async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
});

// Pages of the exported static site to verify.
const PAGES = [
  { name: "about", path: "/", ready: "h1" },
  { name: "radar", path: "/radar/", ready: ".radar-card" },
  { name: "popular", path: "/popular/", ready: ".radar-card" },
  { name: "digest", path: "/digest/", ready: ".week-list" },
  { name: "digest-week", path: "/digest/2026-W01/", ready: ".radar-card" },
  { name: "friends", path: "/friends/", ready: ".char-card" },
];

const SHOT_DIR = join("e2e", "screenshots");

// Returns selectors of elements that stick out past the viewport width — the
// failure mode behind the original "radar isn't responsive" report.
async function overflowingElements(page) {
  return page.evaluate(() => {
    const docWidth = document.documentElement.clientWidth;
    const offenders = [];
    for (const node of document.body.querySelectorAll("*")) {
      const rect = node.getBoundingClientRect();
      // 1px tolerance for sub-pixel rounding.
      if (rect.width > 0 && rect.right > docWidth + 1) {
        const id = node.id ? `#${node.id}` : "";
        const cls = node.className && typeof node.className === "string"
          ? "." + node.className.trim().split(/\s+/).join(".")
          : "";
        offenders.push(`${node.tagName.toLowerCase()}${id}${cls} (right=${Math.round(rect.right)} > ${docWidth})`);
      }
    }
    return offenders.slice(0, 12);
  });
}

for (const pageDef of PAGES) {
  test(`${pageDef.name} has no horizontal overflow`, async ({ page }, testInfo) => {
    await page.goto(pageDef.path, { waitUntil: "networkidle" });
    await page.waitForSelector(pageDef.ready, { timeout: 10_000 });

    // The document must not scroll horizontally.
    const scrollWidth = await page.evaluate(() => document.documentElement.scrollWidth);
    const clientWidth = await page.evaluate(() => document.documentElement.clientWidth);
    const offenders = await overflowingElements(page);

    // Capture the rendered design for review (artifact + report attachment).
    await mkdir(join(SHOT_DIR, testInfo.project.name), { recursive: true });
    const shot = join(SHOT_DIR, testInfo.project.name, `${pageDef.name}.png`);
    await page.screenshot({ path: shot, fullPage: true });
    await testInfo.attach(`${pageDef.name}-${testInfo.project.name}`, {
      path: shot,
      contentType: "image/png",
    });

    expect(
      offenders,
      `elements overflow the viewport on ${testInfo.project.name}:\n${offenders.join("\n")}`,
    ).toEqual([]);
    expect(scrollWidth, "document scrolls horizontally").toBeLessThanOrEqual(clientWidth + 1);
  });
}

for (const pageDef of PAGES) {
  test(`${pageDef.name} fits at 200% text size`, async ({ page }, testInfo) => {
    // The narrowest width that has to work is 320px.
    if (testInfo.project.name === "mobile-360") await page.setViewportSize({ width: 320, height: 740 });
    await page.goto(pageDef.path, { waitUntil: "networkidle" });
    await page.waitForSelector(pageDef.ready, { timeout: 10_000 });
    await page.evaluate(() => {
      document.documentElement.style.fontSize = "200%";
    });

    const shot = join(SHOT_DIR, testInfo.project.name, `${pageDef.name}-200.png`);
    await page.screenshot({ path: shot });

    expect(await overflowingElements(page)).toEqual([]);

    // The parts that stick to the top must stay below each other.
    await page.evaluate(() => window.scrollTo({ top: document.body.scrollHeight, behavior: "instant" }));
    const [header, form] = await page.evaluate(() =>
      [".site-header", ".search-form"].map((selector) => {
        const box = document.querySelector(selector)?.getBoundingClientRect();
        return box && { top: box.top, bottom: box.bottom };
      }),
    );
    if (form) expect(form.top).toBeGreaterThanOrEqual(header.bottom - 1);
    // They leave most of the screen to the content, or scroll away with it.
    const covered = Math.max(header.bottom, form?.bottom ?? 0);
    expect(covered).toBeLessThanOrEqual((page.viewportSize()?.height ?? 0) * 0.4);
  });
}

test("a larger browser text size switches to the narrow layout", async ({ page, context }) => {
  const client = await context.newCDPSession(page);
  await client.send("Page.setFontSizes", { fontSizes: { standard: 32 } });
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  await expect(page.locator(".filter-summary")).toBeVisible();
  expect(await page.locator(".filter-disclosure").evaluate((details) => details.open)).toBe(false);
  expect(await overflowingElements(page)).toEqual([]);
});

test("radar is a single view with no category tabs", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  await expect(page.locator(".radar-tabs")).toHaveCount(0);
  await expect(page.locator(".radar-tab")).toHaveCount(0);
  // radar shows the full set, including non-github items (e.g. lobste.rs).
  const hosts = await page.locator(".radar-card .radar-host").allTextContents();
  expect(hosts.some((h) => !/github\.com$/.test(h))).toBe(true);
});

test("popular is a separate page scoped to github.com links", async ({ page }) => {
  await page.goto("/popular/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  await expect(page.locator("h1")).toHaveText(/Popular on GitHub/i);
  await expect(page.locator("nav a.active")).toHaveText("popular/");
  const hosts = await page
    .locator(".radar-card h2 a")
    .evaluateAll((els) => els.map((e) => new URL(e.href).hostname));
  expect(hosts.length).toBeGreaterThan(0);
  for (const host of hosts) {
    expect(host === "github.com" || host.endsWith(".github.com")).toBe(true);
  }
});

test("nav is not a horizontally draggable strip", async ({ page }) => {
  // The top menu must not scroll sideways: a scrollable nav let the whole menu
  // be dragged on a phone. It should wrap instead, so scrollWidth never exceeds
  // the visible width.
  await page.goto("/popular/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  const overflow = await page.locator("nav").evaluate((el) => ({
    scroll: el.scrollWidth,
    client: el.clientWidth,
    overflowX: getComputedStyle(el).overflowX,
  }));
  expect(overflow.overflowX).not.toBe("auto");
  expect(overflow.overflowX).not.toBe("scroll");
  expect(overflow.scroll, "nav content overflows and can be dragged").toBeLessThanOrEqual(
    overflow.client + 1,
  );
});

test("nav exposes radar and popular as separate pages", async ({ page }) => {
  await page.goto("/", { waitUntil: "networkidle" });
  await expect(page.locator('nav a[href="radar/"]')).toHaveCount(1);
  await expect(page.locator('nav a[href="popular/"]')).toHaveCount(1);
});

test("friends page introduces both mascots with pixel sprites and pose frames", async ({ page }) => {
  await page.goto("/friends/", { waitUntil: "networkidle" });
  await expect(page.locator(".char-card")).toHaveCount(2);
  // Each character's hero sprite and a row of pose frames render as inline SVG.
  await expect(page.locator(".char-hero-sprite svg")).toHaveCount(2);
  expect(await page.locator(".char-frames .frame").count()).toBeGreaterThanOrEqual(6);
  await expect(page.locator(".dochicken-svg").first()).toBeVisible();
  // The friends page is reachable from the primary nav.
  await page.goto("/", { waitUntil: "networkidle" });
  await expect(page.locator('nav a[href="friends/"]')).toHaveCount(1);
});

test("about page renders its project and skill sections opaquely", async ({ page }) => {
  await page.goto("/", { waitUntil: "networkidle" });
  expect(await page.locator(".project-card").count()).toBeGreaterThan(0);
  expect(await page.locator(".skill-group").count()).toBeGreaterThan(0);
  await expect(page.locator('.project-card h3 a[href="https://github.com/irodori-table/irodori-table"]')).toHaveText("Irodori Table");
  await expect(page.locator('.project-card a[href="https://irodori-table.github.io/irodori-docs/"]')).toHaveText("docs");
  await expect(page.locator('.project-card h3 a[href="https://github.com/hjosugi/sql-dialect-fmt"]')).toHaveText("sql-dialect-fmt");
  // toBeVisible() ignores opacity, so assert sections are not faded out (a
  // scroll-reveal effect once left off-screen sections at opacity:0).
  const opacity = await page
    .locator(".section")
    .first()
    .evaluate((n) => getComputedStyle(n).opacity);
  expect(opacity).toBe("1");
});

test("filters collapse on mobile and stay open on wider screens", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  const open = await page.locator(".filter-disclosure").evaluate((d) => d.open);
  const wide = (page.viewportSize()?.width ?? 0) >= 821;
  expect(open).toBe(wide);
});

test("cards show the link host in their meta", async ({ page }) => {
  await page.goto("/popular/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  const hosts = await page.locator(".radar-card .radar-host").allTextContents();
  expect(hosts.length).toBeGreaterThan(0);
  for (const host of hosts) expect(host).toMatch(/(^|\.)github\.com$/);
});

test("cards link to every comment thread", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  const card = page.locator(".radar-card", { hasText: "Show HN" });
  await expect(card.getByRole("link", { name: "42 comments on Hacker News" })).toHaveAttribute(
    "href",
    "https://news.ycombinator.com/item?id=123456789",
  );
  await expect(card.getByRole("link", { name: "comments on Lobsters", exact: true })).toHaveAttribute(
    "href",
    "https://lobste.rs/s/abcdef",
  );
  await expect(card.locator(".radar-meta a")).toHaveCount(2);
});

test("radar lists the newest items first, with a limited head start for votes", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  // The fixtures are one day apart; the third has votes and the second has none.
  const dates = await page.locator(".radar-card .radar-meta span:nth-child(3)").allTextContents();
  expect(dates).toEqual([...dates].sort().reverse());

  const order = await page.evaluate(async () => {
    const { prepare, rank } = await import("/static/radar-search.js");
    const item = (title, hoursAgo, score) =>
      prepare({
        title,
        score,
        published_at: new Date(Date.UTC(2026, 0, 10) - hoursAgo * 3_600_000).toISOString(),
      });
    const items = [
      item("huge, two days old", 48, 5000),
      item("huge, hours old", 10, 5000),
      item("small, hours old", 10, 90),
      item("new", 0),
    ];
    return rank(items, "").map(({ title }) => title);
  });
  expect(order).toEqual(["huge, hours old", "new", "small, hours old", "huge, two days old"]);
});

test("cards render optional thumbnails lazily", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  const thumb = page.locator(".radar-card", { hasText: "サーバ運用とＦＯＯＢＡＲ設計" }).locator(".radar-thumb");
  await expect(thumb).toHaveAttribute("src", "https://i.ytimg.com/vi/abc123/hqdefault.jpg");
  await expect(thumb).toHaveAttribute("loading", "lazy");
  await expect(thumb).toHaveAttribute("alt", "");
});

test("score renders a labelled points value with a tooltip", async ({ page }) => {
  await page.goto("/popular/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  const score = page.locator(".radar-score").first();
  await expect(score).toHaveText(/▲\s*\d+\s*pts/);
  await expect(score).toHaveAttribute("title", /points/i);
});

test("static assets are cache-busted with a version query", async ({ page }) => {
  // Fail the build if a deploy could be masked by stale CSS/JS caches.
  const requests = [];
  page.on("request", (req) => {
    const url = req.url();
    if (/\/static\/.+\.(css|js)(\?|$)/.test(url)) requests.push(url);
  });
  const failed = [];
  page.on("requestfailed", (req) => failed.push(req.url()));

  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  expect(requests.length).toBeGreaterThan(0);
  for (const url of requests) {
    expect(url, `asset not versioned: ${url}`).toMatch(/\?v=[0-9a-f]{8}/);
  }
  // A versioned import that 404s would break the page; assert none failed.
  expect(failed.filter((u) => /\/static\/.+\.js/.test(u))).toEqual([]);
});

test("radar defers archive payload until search", async ({ page }) => {
  const payloads = [];
  page.on("request", (req) => {
    const url = req.url();
    if (url.includes("/radar-data/")) payloads.push(new URL(url).pathname);
  });

  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  expect(payloads.some((path) => path.endsWith("/items-recent.json"))).toBe(true);
  expect(payloads.some((path) => path.endsWith("/items-archive.json"))).toBe(false);

  await page.locator("#radar-search").fill("replication");
  await page.locator("#static-search-form").press("Enter");

  await expect.poll(() => payloads.some((path) => path.endsWith("/items-archive.json"))).toBe(true);
  await expect(page.locator(".radar-card", { hasText: "Designing a globally distributed data service" })).toBeVisible();
});

test("radar search input stays inside the viewport", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  const input = page.locator("#radar-search");
  await expect(input).toBeVisible();
  const box = await input.boundingBox();
  const clientWidth = await page.evaluate(() => document.documentElement.clientWidth);
  expect(box, "search input has a box").not.toBeNull();
  expect(box.x + box.width, "search input overflows").toBeLessThanOrEqual(clientWidth + 1);
});

for (const query of ["サーバー", "にほんご", "foobar"]) {
  test(`radar search normalizes Japanese/fullwidth query ${query}`, async ({ page }) => {
    await page.goto("/radar/", { waitUntil: "networkidle" });
    await page.waitForSelector(".radar-card");

    await page.locator("#radar-search").fill(query);
    await page.locator("#static-search-form").press("Enter");

    const card = page.locator(".radar-card", { hasText: "サーバ運用とＦＯＯＢＡＲ設計" });
    await expect(card).toBeVisible();
  });
}

test("radar results support keyboard navigation, save, and open", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  const input = page.locator("#radar-search");
  await page.keyboard.press("/");
  await expect(input).toBeFocused();
  await input.fill("a");
  await page.keyboard.press("Enter");

  const cards = page.locator("[data-result-card]");
  expect(await cards.count()).toBeGreaterThan(1);
  const first = cards.nth(0);
  const second = cards.nth(1);
  const firstUrl = await first.locator("h2 a").getAttribute("href");

  await page.keyboard.press("j");
  await expect(first).toBeFocused();
  await page.keyboard.press("j");
  await expect(second).toBeFocused();
  await page.keyboard.press("k");
  await expect(first).toBeFocused();

  await page.keyboard.press("s");
  await expect(first.locator(".save-btn")).toHaveText(/saved/);

  await page.evaluate(() => {
    window.__openedByKeyboard = [];
    window.open = (url) => {
      window.__openedByKeyboard.push(url);
      return null;
    };
  });
  await page.keyboard.press("o");
  await expect.poll(() => page.evaluate(() => window.__openedByKeyboard[0])).toBe(firstUrl);
});

test("saved items can be exported and imported", async ({ page }) => {
  await page.goto("/radar/", { waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");

  const card = page.locator("[data-result-card]").first();
  const title = await card.locator("h2 a").textContent();
  await card.locator(".save-btn").click();
  await expect(card.locator(".save-btn")).toHaveText(/saved/);

  await openFilters(page);
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.locator("[data-export-saved]").click(),
  ]);
  const savedPath = await download.path();
  expect(savedPath).toBeTruthy();

  await page.evaluate(() => window.localStorage.removeItem("hjosugi-hub-saved"));
  await page.reload({ waitUntil: "networkidle" });
  await page.waitForSelector(".radar-card");
  await expect(page.locator("[data-result-card]", { hasText: title }).locator(".save-btn")).toHaveText(/save/);

  await openFilters(page);
  await page.locator("[data-import-saved]").setInputFiles(savedPath);
  await expect(page.locator("[data-result-card]", { hasText: title }).locator(".save-btn")).toHaveText(/saved/);
});

async function openFilters(page) {
  await page.locator(".filter-disclosure").evaluate((details) => {
    details.open = true;
  });
}
