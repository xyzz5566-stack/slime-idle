#!/usr/bin/env python3
"""用 Playwright Chromium 拍線上版遊戲畫面（1080x1920，無瀏覽器外框）。

用法：python3 tools/capture_shots.py
輸出：store/raw/<name>.png
"""
import asyncio
import os
import sys

ROOT = "/home/node/.openclaw/workspace/projects/slime_idle"
OUT = os.path.join(ROOT, "store/raw")
URL = "http://127.0.0.1:3001/index.html?v=shots1"
CHROME = os.path.expanduser(
    "~/.cache/ms-playwright/chromium-1248/chrome-linux64/chrome"
)

# (輸出檔名, 底部按鈕索引, 上方圓鍵索引, 額外等待秒數)
# 底部六格：0 釣魚 1 戰鬥 2 挖礦 3 烹飪 4 史萊姆 5 農場
PLAN = [
    ("03-home", None, None, 0),
    ("01-fishing", 0, None, 1.5),
    ("02-territory", None, 2, 1.5),
    ("04-cooking", 3, None, 1.5),
    ("05-market", None, 3, 1.5),
    ("06-mine", 2, None, 1.5),
]


async def main():
    from playwright.async_api import async_playwright

    os.makedirs(OUT, exist_ok=True)
    async with async_playwright() as p:
        browser = await p.chromium.launch(
            executable_path=CHROME,
            args=["--no-sandbox", "--disable-dev-shm-usage"],
        )
        ctx = await browser.new_context(
            viewport={"width": 1080, "height": 1920},
            device_scale_factor=1,
            user_agent=(
                "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 "
                "(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36"
            ),
        )
        page = await ctx.new_page()
        page.on("console", lambda m: print("  [console]", m.text[:160]))
        await page.goto(URL, wait_until="load", timeout=120000)
        print("loaded, waiting for canvas")
        await page.wait_for_selector("canvas", timeout=120000)
        await page.wait_for_timeout(12000)

        for name, bottom, circle, extra in PLAN:
            if bottom is not None:
                await click_bottom(page, bottom)
                await page.wait_for_timeout(1800)
            if circle is not None:
                await click_circle(page, circle)
                await page.wait_for_timeout(1800)
            if extra:
                await page.wait_for_timeout(int(extra * 1000))
            path = os.path.join(OUT, f"{name}.png")
            await page.screenshot(path=path)
            print("shot", name, os.path.getsize(path))
        await browser.close()


async def click_bottom(page, index):
    """底部六格：寬 1080，各 360；分兩列（上列 0-2、下列 3-5）。"""
    col = index % 3
    row = index // 3
    x = int(1080 / 3 * (col + 0.5))
    y = 1920 - (150 if row == 0 else 45)
    await page.mouse.click(x, y)


async def click_circle(page, index):
    """右��四顆圓鍵：垂直排列於 x≈988。"""
    y = 115 + index * 128
    await page.mouse.click(988, y)


if __name__ == "__main__":
    asyncio.run(main())
