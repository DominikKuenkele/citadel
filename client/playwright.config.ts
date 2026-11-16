import { defineConfig, devices } from '@playwright/test';

const port = 5199;

export default defineConfig({
	testDir: 'e2e',
	testMatch: '*.pw.ts',
	fullyParallel: true,
	use: { baseURL: `http://localhost:${port}` },
	projects: [
		{ name: 'desktop', use: devices['Desktop Chrome'] },
		{ name: 'phone', use: devices['Pixel 7'] }
	],
	webServer: {
		// The dev server compiles on the first request, which on a busy CI runner took the first
		// tests past their timeouts.
		command: `npm run build && npm run preview -- --port ${port} --strictPort`,
		port,
		reuseExistingServer: true,
		stderr: 'ignore'
	}
});
