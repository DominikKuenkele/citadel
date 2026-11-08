import type { ClientInit, HandleClientError } from '@sveltejs/kit/hooks';
import { isApp, setUpApp, Unreachable } from '#lib/app.ts';

// Before any load runs: layouts and pages load in parallel, so a layout can't do this in time.
export const init: ClientInit = async () => {
	if (isApp) await setUpApp();
};

export const handleError: HandleClientError = ({ error }) => {
	if (error instanceof Unreachable)
		return { message: 'Citadel could not be reached.', unreachable: true };
	console.error(error);
	return { message: 'Something went wrong.' };
};
