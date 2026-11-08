import { expect, test } from '@playwright/test';
import { fakeApi } from './fakeApi.ts';

test('filters the library by a group', async ({ page, isMobile }) => {
	const api = await fakeApi(page);
	await page.goto('/library');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();

	if (isMobile) await page.getByRole('button', { name: 'All papers' }).click();
	await page
		.getByRole('link', { name: /Thesis/ })
		.first()
		.click();
	await expect(page).toHaveURL(/group=1/);
	expect(api.calls.some((call) => call.query.get('group') === '1')).toBe(true);
});

test('adds a group', async ({ page, isMobile }) => {
	const api = await fakeApi(page);
	await page.goto('/library');
	if (isMobile) await page.getByRole('button', { name: 'All papers' }).click();

	await page
		.getByRole('button', { name: /new group|add a group$/i })
		.first()
		.click();
	await page.keyboard.type('Teaching');
	await page.keyboard.press('Enter');
	await expect(page.getByRole('link', { name: /Teaching/ }).first()).toBeVisible();
	expect(api.changes()[0]?.body).toMatchObject({ name: 'Teaching' });
});

test('leaves a group that no longer exists', async ({ page }) => {
	await fakeApi(page);
	await page.goto('/library?group=99&sort=recency');

	await expect(page.getByRole('alert')).toHaveText('That group no longer exists.');
	await expect(page).toHaveURL(/library\?sort=recency$/);
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();
});
