export function toggleTheme(): void {
	const dark = document.documentElement.classList.toggle('dark');
	try {
		localStorage.setItem('theme', dark ? 'dark' : 'light');
	} catch {
		// Storage can be unavailable (private windows); the page still switches.
	}
}
