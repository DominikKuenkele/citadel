import { expect, test } from '@playwright/test';
import { fakeApi } from './fakeApi.ts';

test('lists the papers and searches them on the server', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();

	await page
		.getByRole('searchbox', { name: 'Search' })
		.or(page.getByLabel('Search'))
		.fill('speech');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeHidden();
	await expect(page.getByRole('heading', { name: 'Translating speech' })).toBeVisible();
	expect(api.calls.some((call) => call.query.get('q') === 'speech')).toBe(true);
	await expect(page).toHaveURL(/q=speech/);
});

test('changes between cards and compact without asking the server', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/');
	await expect(page.getByText('The abstract of Parsing with grammars.')).toBeVisible();

	const before = api.calls.length;
	await page
		.getByRole('button', { name: 'Compact' })
		.or(page.getByRole('radio', { name: 'Compact' }))
		.click();
	await expect(page.getByText('The abstract of Parsing with grammars.')).toBeHidden();
	expect(api.calls.length).toBe(before);
});

test('shows a star at once, before the server answers', async ({ page }) => {
	const api = await fakeApi(page);
	let answerNow = () => {};
	api.state.hold = new Promise((resolve) => (answerNow = resolve));
	await page.goto('/');

	const tile = page.getByRole('article').filter({ hasText: 'Parsing with grammars' });
	await tile.getByRole('button', { name: 'Show details' }).click();
	await tile.getByRole('button', { name: 'Star: worth keeping' }).click();
	await expect(tile.getByRole('button', { name: 'Unstar' })).toBeVisible();
	expect(api.changes()).toHaveLength(1);
	answerNow();
	await expect(tile.getByRole('button', { name: 'Unstar' })).toBeVisible();
});

test('picks a date range, going on from From to Until', async ({ page }) => {
	await fakeApi(page);
	await page.goto('/');

	await page.getByRole('button', { name: 'Published from' }).click();
	const from = page.getByRole('dialog', { name: 'Published from' });
	await from.getByRole('button', { name: /^10\./ }).click();
	const until = page.getByRole('dialog', { name: 'Published until' });
	await until.getByRole('button', { name: /^20\./ }).click();
	await expect(page).toHaveURL(/from=.*-10.*to=.*-20/);
});

test('sorts through the themed menu', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/');

	await page.getByRole('combobox', { name: 'Sort by' }).click();
	await page.getByRole('option', { name: 'Recency' }).getByRole('button').click();
	await expect(page).toHaveURL(/sort=recency/);
	expect(api.calls.some((call) => call.query.get('sort') === 'recency')).toBe(true);
});

test('makes a paper a seed of a topic through the themed menu', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/');

	const tile = page.getByRole('article').filter({ hasText: 'Parsing with grammars' });
	await tile.getByRole('button', { name: 'Show details' }).click();
	await tile.getByRole('combobox', { name: 'Make this a seed of a topic' }).click();
	await page.getByRole('option', { name: 'Syntax' }).getByRole('button').click();
	await expect(tile.getByText('Seed of Syntax')).toBeVisible();
	expect(api.changes()[0]?.path).toBe('/api/topics/5/papers/1/seed');
});
