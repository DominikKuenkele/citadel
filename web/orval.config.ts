import { defineConfig } from 'orval';

// Generated from openapi.yaml, which the server writes (`task api`); never edited by hand.
// Responses are checked against their Zod schemas, so a server that answers differently than
// the client expects fails loudly at the boundary.
export default defineConfig({
	citadel: {
		input: { target: './openapi.yaml' },
		output: {
			target: './src/lib/api/generated/client.ts',
			schemas: { path: './src/lib/api/generated/model', type: 'zod' },
			client: 'fetch',
			mode: 'single',
			override: { fetch: { runtimeValidation: true } }
		}
	}
});
