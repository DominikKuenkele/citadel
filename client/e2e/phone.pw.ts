import { expect, test, type Page } from '@playwright/test';
import { fakeApi } from './fakeApi.ts';

test.skip(({ isMobile }) => !isMobile, 'Only phones have sheets and swiping.');

async function swipe(page: Page, from: [number, number], to: [number, number]) {
	const touch = await page.context().newCDPSession(page);
	const at = ([x, y]: [number, number]) => ({ touchPoints: [{ x, y }] });
	await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', ...at(from) });
	for (let step = 1; step <= 8; step++) {
		const point: [number, number] = [
			from[0] + ((to[0] - from[0]) * step) / 8,
			from[1] + ((to[1] - from[1]) * step) / 8
		];
		await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', ...at(point) });
	}
	await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
}

test('menus are bottom sheets that a swipe down closes', async ({ page }) => {
	await fakeApi(page);
	await page.goto('/');

	await page.getByRole('combobox', { name: 'Sort by' }).click();
	const handle = page.locator('[data-sheet-handle]');
	const box = (await handle.boundingBox())!;
	const viewport = page.viewportSize()!;
	expect(box.width).toBe(viewport.width);

	const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
	await swipe(page, [x, y], [x, y + 300]);
	await expect(handle).toBeHidden();
});

test('a swipe changes tabs, anywhere on the page', async ({ page }) => {
	await fakeApi(page);
	await page.goto('/');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();

	await swipe(page, [340, 500], [60, 500]);
	await expect(page).toHaveURL(/\/library/);
});

test('groups are reordered by touch, by their handle', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/library');
	await page.getByRole('button', { name: 'All papers' }).click();
	// Measured once the sheet has slid into place.
	await page.waitForFunction(() => document.getAnimations().length === 0);

	const handle = (await page.getByRole('button', { name: 'Move Teaching' }).boundingBox())!;
	const thesis = (await page.locator('[data-sheet-content] [data-group="1"]').boundingBox())!;
	await swipe(
		page,
		[handle.x + handle.width / 2, handle.y + handle.height / 2],
		[thesis.x + 60, thesis.y + 4]
	);

	await expect.poll(() => api.changes().map((call) => call.path)).toEqual(['/api/groups/3/place']);
	expect(api.changes()[0]?.body).toEqual({ position: 0 });
});
