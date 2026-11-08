import { postApiClientErrors } from '#lib/api/generated/client.ts';
import { isApp } from '#lib/app.ts';

const quietFor = 60 * 1000;
const lastSent = new Map<string, number>();

// What only a device's console would otherwise know of. Each message at most once a minute, and
// a report that fails is dropped: it must never become an error of its own.
export function reportError(error: unknown): void {
	const message = error instanceof Error ? `${error.name}: ${error.message}` : String(error);
	const now = Date.now();
	if (now - (lastSent.get(message) ?? 0) < quietFor) return;
	lastSent.set(message, now);
	const platform = !isApp ? 'web' : navigator.userAgent.includes('Android') ? 'android' : 'desktop';
	postApiClientErrors({ message, page: location.pathname, platform }).catch(() => {});
}
