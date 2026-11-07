import { expect, test } from '@playwright/test';
import { fakeApi } from './fakeApi.ts';

test('rates a venue through the themed menu', async ({ page }) => {
	const api = await fakeApi(page);
	await page.goto('/settings');

	await page.getByRole('combobox', { name: 'Tier of acl' }).click();
	await page
		.getByRole('option', { name: /^Default/ })
		.getByRole('button')
		.click();
	await expect.poll(() => api.changes().length).toBe(1);
	expect(api.changes()[0]).toMatchObject({ path: '/api/settings/tiers', body: { venue: 'acl' } });
	await expect(page.getByText('Saved')).toBeVisible();
});
