import type { ClientInit } from '@sveltejs/kit/hooks';
import { isApp, setUpApp } from '#lib/app.ts';

// Before any load runs: layouts and pages load in parallel, so a layout can't do this in time.
export const init: ClientInit = async () => {
	if (isApp) await setUpApp();
};
