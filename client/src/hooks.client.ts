import type { ClientInit, HandleClientError } from '@sveltejs/kit/hooks';
import { isApp, setUpApp, Unreachable } from '#lib/app.ts';

// Before any load runs: layouts and pages load in parallel, so a layout can't do this in time.
export const init: ClientInit = async () => {
	if (isApp) await setUpApp();
};

export const handleError: HandleClientError = ({ error }) =>
	error instanceof Unreachable
		? { message: 'Citadel could not be reached.', unreachable: true }
		: { message: 'Something went wrong.' };
