import { expect, test } from '@playwright/test';
import { fakeApi } from './fakeApi.ts';

const listed = {
	authors: [],
	abstract: '',
	publishedOn: '2026-01-01',
	datePrecision: 'day',
	tier: 'tier1',
	score: { total: 0.5, components: [] }
};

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

test('searches by meaning when asked to', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/');

	await page.getByRole('combobox', { name: 'Match by' }).click();
	await page.getByRole('option', { name: 'Meaning' }).getByRole('button').click();
	await expect(page.getByPlaceholder('Describe an idea…')).toBeVisible();
	await page.getByPlaceholder('Describe an idea…').fill('parsing sentences');
	await expect
		.poll(() =>
			api.calls.some(
				(call) =>
					call.query.get('match') === 'meaning' && call.query.get('q') === 'parsing sentences'
			)
		)
		.toBe(true);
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

test('tab links lead back to the filters a page was left with', async ({ page }) => {
	await fakeApi(page);
	await page.goto('/');
	await page.getByLabel('Search').fill('speech');
	await expect(page).toHaveURL(/q=speech/);

	await page.getByRole('link', { name: 'Library', exact: true }).locator('visible=true').click();
	await expect(page).toHaveURL(/library/);
	await page.getByRole('link', { name: 'Papers', exact: true }).locator('visible=true').click();
	await expect(page).toHaveURL(/q=speech/);
});

test('leaving a page drops the search still being typed', async ({ page }) => {
	await fakeApi(page);
	// The next page loads for longer than the search waits for more typing.
	await page.route(
		(url) => url.pathname.startsWith('/api/settings/'),
		async (route) => {
			await new Promise((resolve) => setTimeout(resolve, 1000));
			await route.fallback();
		}
	);
	await page.goto('/');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();

	await page.getByLabel('Search').pressSequentially('sp');
	await page.getByRole('link', { name: 'Settings', exact: true }).locator('visible=true').click();
	await expect(page).toHaveURL(/settings/);
	await page.waitForTimeout(600);
	await expect(page).toHaveURL(/settings/);
});

test('goes to another tab at once and loads it there', async ({ page }) => {
	await fakeApi(page);
	let release = () => {};
	const held = new Promise<void>((resolve) => (release = resolve));
	await page.route(
		(url) => url.pathname.startsWith('/api/settings/'),
		async (route) => {
			await held;
			await route.fallback();
		}
	);
	await page.goto('/');
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeVisible();

	await page.getByRole('link', { name: 'Settings', exact: true }).locator('visible=true').click();
	await expect(page.getByRole('heading', { name: 'Parsing with grammars' })).toBeHidden();
	await expect(page.getByRole('status', { name: 'Loading' })).toBeVisible();
	release();
	await expect(page.getByRole('status', { name: 'Loading' })).toBeHidden();
	await expect(page).toHaveURL(/settings/);
});

test('a page still loading stays out of a list filtered meanwhile', async ({ page }) => {
	await fakeApi(page);
	let release = () => {};
	const held = new Promise<void>((resolve) => (release = resolve));
	await page.route(
		(url) => url.pathname === '/api/papers',
		async (route) => {
			const url = new URL(route.request().url());
			const list = url.searchParams.get('q') ?? 'old';
			const number = Number(url.searchParams.get('page') ?? 1);
			if (number === 2) await held;
			const papers = Array.from({ length: 20 }, (_, index) => ({
				...listed,
				paperId: 1000 * number + index + (list === 'old' ? 0 : 500),
				title: `${list} ${number}-${index}`
			}));
			await route.fulfill({ json: { papers, total: 100, pageSize: 20 } });
		}
	);
	const secondPage = page.waitForRequest((request) => request.url().includes('page=2'));
	await page.goto('/');
	await expect(page.getByRole('heading', { name: 'old 1-0' })).toBeVisible();
	await page.evaluate(() => scrollTo(0, document.body.scrollHeight));
	await secondPage;

	await page.getByLabel('Search').fill('new');
	await page.getByLabel('Search').press('Enter');
	await expect(page.getByRole('heading', { name: 'new 1-0' })).toBeVisible();
	release();
	await page.waitForTimeout(200);
	await expect(page.getByRole('heading', { name: /^old/ })).toHaveCount(0);
});
