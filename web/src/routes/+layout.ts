import { redirect } from '@sveltejs/kit';
import { isApp, signedIn } from '#lib/app.ts';
import type { LayoutLoad } from './$types';

// Rendered in the browser only, so the same build runs in the Tauri apps.
export const ssr = false;

let started = false;

export const load: LayoutLoad = async ({ url }) => {
	if (isApp && !signedIn() && url.pathname !== '/connect') redirect(307, '/connect');
	const starting = !started;
	started = true;
	// Rankings need the server; what's on the device doesn't.
	if (isApp && starting && !navigator.onLine && url.pathname === '/') redirect(307, '/library');
};
