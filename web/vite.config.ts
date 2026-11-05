import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'vite';

export default defineConfig({
	plugins: [
		tailwindcss(),
		sveltekit({
			compilerOptions: {
				// Runes everywhere except in libraries; can go with Svelte 6.
				runes: ({ filename }) =>
					filename.split(/[/\\]/).includes('node_modules') ? undefined : true
			},
			// A single-page app: every path is answered by index.html and routed in the browser,
			// which is also what the Tauri apps load.
			adapter: adapter({ fallback: 'index.html' }),
			// Under /app while the server's own pages still answer at the root.
			paths: { base: '/app' }
		})
	],
	server: {
		// Citadel on its usual port; DEV_USER stands in for the login there.
		proxy: { '/api': 'http://localhost:8080' }
	}
});
