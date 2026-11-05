// Each page keeps its last filters for the browser tab's session, so switching tabs and back
// finds them as they were.
const key = (path: string) => `filters:${path}`;

export function remember(path: string, search: string): void {
	try {
		sessionStorage.setItem(key(path), search);
	} catch {
		// Storage can be unavailable; the filters then only live in the URL.
	}
}

export function recalled(path: string): string {
	try {
		return sessionStorage.getItem(key(path)) ?? '';
	} catch {
		return '';
	}
}
