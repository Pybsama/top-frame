const { test, expect } = require("@playwright/test");

// The bar of hidden icons under the chevron (ui/panel.html, `hide.reveal_as` "panel").

/** Opens the bar on the mock backend and keeps what it asks the app to do. */
async function open(page, items) {
  await page.addInitScript((items) => {
    window.__asked = [];
    let real;
    Object.defineProperty(window, "__TAURI__", {
      configurable: true,
      get: () => real,
      set: (mock) => {
        const invoke = mock.core.invoke;
        real = {
          core: {
            invoke: async (name, a) => {
              window.__asked.push(name === "rpc" ? [a.cmd, a.args] : [name, a]);
              return items && a && a.cmd === "hidden_list" ? { items } : invoke(name, a);
            },
          },
        };
      },
    });
  }, items);
  // The mock backend leaves `window.__TAURI__` alone when there is one, so it is set here by its own script.
  await page.goto("/panel.html#mock-panel");
}

const asked = (page, cmd) => page.evaluate((c) => window.__asked.filter(([n]) => n === c).map(([, a]) => a), cmd);

test("lists the hidden icons, Always Hidden apart, and reports its size", async ({ page }) => {
  await open(page);
  await expect(page.locator(".item .name")).toHaveText(["Safari", "Tailscale", "Dropbox", "Wi-Fi", "Clock", "Updater"]);
  await expect(page.locator(".head")).toHaveText("Always Hidden");
  await expect(page.locator(".row").nth(1).locator(".name")).toHaveText(["Updater"]);
  await expect(page.locator(".item .pic.sys svg")).toHaveCount(2);
  const [size] = await asked(page, "panel_ready");
  expect(size.width).toBeGreaterThan(200);
  expect(size.width).toBeLessThanOrEqual(560);
  expect(size.height).toBeGreaterThan(60);
});

test("a click opens that icon's menu and closes the bar, once", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Tailscale" }).dblclick();
  await expect.poll(() => asked(page, "close_window")).toHaveLength(1);
  expect(await asked(page, "hidden_open")).toEqual([{ id: "com.tailscale.ipn.macos", right: false }]);
});

test("a right click opens the icon's right-click menu", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Dropbox" }).click({ button: "right" });
  await expect.poll(() => asked(page, "hidden_open")).toEqual([{ id: "com.dropbox.client", right: true }]);
});

test("arrows move along the icons, Return opens and Escape closes", async ({ page }) => {
  await open(page);
  await expect(page.locator(".item")).toHaveCount(6);
  await page.keyboard.press("ArrowRight");
  await page.keyboard.press("ArrowRight");
  await expect(page.getByRole("button", { name: "Tailscale" })).toBeFocused();
  await page.keyboard.press("Escape");
  await expect.poll(() => asked(page, "close_window")).toHaveLength(1);
  await page.keyboard.press("Enter");
  await expect.poll(() => asked(page, "hidden_open")).toEqual([{ id: "com.tailscale.ipn.macos", right: false }]);
});

test("typing narrows the icons, Return opens the first and Escape clears before it closes", async ({ page }) => {
  await open(page);
  await expect(page.locator(".item")).toHaveCount(6);
  await page.keyboard.type("op");
  await expect(page.locator(".item:visible .name")).toHaveText(["Dropbox"]);
  await expect(page.locator(".typed")).toHaveText("Find: op");
  await page.keyboard.press("Backspace");
  await page.keyboard.press("Backspace");
  await expect(page.locator(".item:visible")).toHaveCount(6);
  await page.keyboard.type("zz");
  await expect(page.locator(".typed")).toHaveText("Nothing has “zz”");
  await page.keyboard.press("Escape");
  await expect(page.locator(".item:visible")).toHaveCount(6);
  expect(await asked(page, "close_window")).toHaveLength(0);
  await page.keyboard.type("wi-");
  await page.keyboard.press("Enter");
  await expect.poll(() => asked(page, "hidden_open")).toEqual([{ id: "sys:6", right: false }]);
});

test("what you open most comes first the next time", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Dropbox" }).click();
  await expect.poll(() => asked(page, "close_window")).toHaveLength(1);
  await page.reload();
  await expect(page.locator(".item .name")).toHaveText(["Dropbox", "Safari", "Tailscale", "Wi-Fi", "Clock", "Updater"]);
});

test("a bar started ahead of the click waits for it, then reads the icons again", async ({ page }) => {
  await page.addInitScript(() => { window.__WARM = true; });
  await open(page);
  await expect.poll(() => asked(page, "panel_ready")).toHaveLength(1);
  const calls = await page.evaluate(() => window.__asked.map(([n]) => n).filter((n) => n !== "set_theme"));
  expect(calls).toEqual(["hidden_list", "panel_wait", "hidden_list", "panel_ready"]);
});

test("the foot brings the icons back or opens their settings", async ({ page }) => {
  await open(page);
  await page.getByRole("button", { name: "Show on menu bar" }).click();
  await expect.poll(() => asked(page, "hide_mode")).toEqual([{ mode: "revealed" }]);
});

test("a name is shown as text, never as markup", async ({ page }) => {
  await open(page, [{ id: "com.example.x", name: "<img src=x>", icon: null, always: false }]);
  await expect(page.locator(".item .name")).toHaveText("<img src=x>");
  await expect(page.locator("#panel img")).toHaveCount(0);
});

test("with no hidden icon running the bar says so", async ({ page }) => {
  await open(page, []);
  await expect(page.locator(".empty")).toHaveText("No hidden icon is running");
});

test("wears the custom colours and the scheduled appearance, as the dashboard does", async ({ page }) => {
  await page.clock.setFixedTime(new Date(2026, 0, 1, 23, 0));
  await page.addInitScript(() => {
    localStorage.setItem("bw-customtheme", JSON.stringify({ "--fg": "#ff0000", "--bad name": "x" }));
    localStorage.setItem("bw-appearance", "schedule");
  });
  await open(page);
  await expect(page.locator(".head")).toBeVisible();
  const look = await page.evaluate(() => [document.documentElement.style.getPropertyValue("--fg"), document.documentElement.style.colorScheme]);
  expect(look).toEqual(["#ff0000", "dark"]);
  expect((await asked(page, "set_theme"))[0]).toEqual({ mode: "dark" });
});

test("Settings offers the bar below as what the chevron does", async ({ page }) => {
  await page.goto("/index.html#mock-settings");
  await page.getByRole("button", { name: "Hide icons" }).click();
  await expect(page.getByLabel("Chevron click").locator("option[value=panel]")).toHaveText("Shows them in a bar below");
});
