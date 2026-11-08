import { redirect } from '@sveltejs/kit';
import { isApp, signedIn } from '#lib/app.ts';
import { library } from '#lib/library/library.ts';
import { showToast } from '#lib/ui/toast.svelte.ts';
import type { LayoutLoad } from './$types';

// Rendered in the browser only, so the same build runs in the Tauri apps.
export const ssr = false;

let started = false;

export const load: LayoutLoad = async ({ url, depends, untrack }) => {
	depends('app:groups');
	const path = untrack(() => url.pathname);
	if (isApp && !signedIn() && path !== '/connect') redirect(307, '/connect');
	const starting = !started;
	started = true;
	// Rankings need the server; what's on the device doesn't.
	if (isApp && starting && !navigator.onLine && path === '/') redirect(307, '/library');
	if (path.startsWith('/connect')) return { groups: [], groupsLoaded: false };
	try {
		return { groups: await library.groups(), groupsLoaded: true };
	} catch (error) {
		// An error here would leave no layout for the error page to appear in.
		console.warn('Loading the groups failed', error);
		showToast('The groups could not be loaded.');
		return { groups: [], groupsLoaded: false };
	}
};
