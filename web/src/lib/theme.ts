// The choice is kept per browser; without one, the theme follows the system. Storage can be
// unavailable (private windows, blocked site data), in which case the toggle still works for
// the page.
export function toggleTheme(): void {
	const dark = document.documentElement.classList.toggle('dark');
	try {
		localStorage.setItem('theme', dark ? 'dark' : 'light');
	} catch {
		// Not kept, but switched for this page.
	}
}
