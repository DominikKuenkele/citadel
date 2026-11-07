// See https://svelte.dev/docs/kit/types#app.d.ts
// for information about these interfaces
declare global {
	interface ImportMetaEnv {
		// The server the apps are built for; the web client is served by it and goes unset.
		readonly VITE_SERVER_URL: string;
		// The development app has its own, as it is an app of its own.
		readonly VITE_LOGIN_SCHEME?: string;
	}

	namespace App {
		interface Error {
			message: string;
			// There is no server to be had, as opposed to something being wrong.
			unreachable?: boolean;
		}
		// interface Locals {}
		// interface PageData {}
		// interface PageState {}
		// interface Platform {}
	}
}

export {};
