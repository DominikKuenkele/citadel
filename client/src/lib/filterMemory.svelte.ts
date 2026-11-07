// Each page keeps its last filters for the browser tab's session, so switching tabs and back
// finds them as they were. Held here as well, for links to show them as they change.
const key = (path: string) => `filters:${path}`;
const known = $state<Record<string, string>>({});

export function remember(path: string, search: string): void {
	known[path] = search;
	try {
		sessionStorage.setItem(key(path), search);
	} catch {
		// Storage can be unavailable; the filters then last until the page is closed.
	}
}

export function recalled(path: string): string {
	const search = known[path];
	if (search !== undefined) return search;
	try {
		return sessionStorage.getItem(key(path)) ?? '';
	} catch {
		return '';
	}
}
