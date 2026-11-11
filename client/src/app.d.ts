declare global {
	interface ImportMetaEnv {
		readonly VITE_SERVER_URL: string;
		readonly VITE_LOGIN_SCHEME?: string;
	}

	namespace App {
		interface Error {
			message: string;
			unreachable?: boolean;
		}
	}
}

export {};
