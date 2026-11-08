import type { ClientInit, HandleClientError } from '@sveltejs/kit/hooks';
import { isApp, setUpApp, Unreachable } from '#lib/app.ts';
import { reportError } from '#lib/report.ts';

// Before any load runs: layouts and pages load in parallel, so a layout can't do this in time.
export const init: ClientInit = async () => {
	if (isApp) await setUpApp();
	addEventListener('unhandledrejection', (event) => {
		if (!(event.reason instanceof Unreachable)) reportError(event.reason);
	});
};

export const handleError: HandleClientError = ({ error }) => {
	if (error instanceof Unreachable)
		return { message: 'Citadel could not be reached.', unreachable: true };
	console.error(error);
	reportError(error);
	return { message: 'Something went wrong.' };
};
