import { defineConfig } from 'orval';

export default defineConfig({
	citadel: {
		input: { target: './openapi.yaml' },
		output: {
			target: './src/lib/api/generated/client.ts',
			schemas: { path: './src/lib/api/generated/model', type: 'zod' },
			client: 'fetch',
			mode: 'single',
			clean: true,
			override: { fetch: { runtimeValidation: true } }
		}
	}
});
