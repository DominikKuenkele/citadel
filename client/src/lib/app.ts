// The Tauri apps run the same client from their own files, built for one server. They sign in
// once through the browser and then send a token of the device.
import { ok } from '#lib/api/ok.ts';
import { showToast } from '#lib/ui/toast.svelte.ts';

export const isApp = typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;

const server = import.meta.env.VITE_SERVER_URL;
const tokenKey = 'citadel.token';
const connectTimeout = 10 * 1000;
// A connection can die without saying so, and nothing would ever come of a request on it. PDFs can
// simply take long, and asking again later costs nothing.
const answerTimeout = 2 * 60 * 1000;

// The server didn't answer at all, as opposed to answering that something is wrong.
export class Unreachable extends Error {}

export function signedIn(): boolean {
	return localStorage.getItem(tokenKey) !== null;
}

export async function setUpApp(): Promise<void> {
	const { fetch: appFetch } = await import('@tauri-apps/plugin-http');
	const { openUrl } = await import('@tauri-apps/plugin-opener');

	// The generated API calls use relative URLs. Tauri's HTTP plugin sends them from outside the
	// webview, where the server needs no cross-origin rules.
	const webviewFetch = globalThis.fetch;
	globalThis.fetch = async (input, init) => {
		if (typeof input !== 'string' || !input.startsWith('/api/')) return webviewFetch(input, init);
		const headers = new Headers(init?.headers);
		// Any Authorization header gets past the auth proxy's login, which the login's own last
		// step can't go through: the app is still signing in.
		const token = localStorage.getItem(tokenKey);
		headers.set('Authorization', token ? `Bearer ${token}` : 'Login');
		const limit = input.endsWith('/pdf') ? {} : { signal: AbortSignal.timeout(answerTimeout) };
		const response = await appFetch(server + input, {
			...limit,
			...init,
			headers,
			connectTimeout
		}).catch(() => {
			throw new Unreachable();
		});
		if (response.status === 401 && location.pathname !== '/connect') {
			localStorage.removeItem(tokenKey);
			location.assign('/connect');
		}
		return response;
	};

	// Whatever only the server can do, tried without one.
	addEventListener('unhandledrejection', (event) => {
		if (event.reason instanceof Unreachable) showToast('That needs a connection.');
	});

	// A webview doesn't open new windows; links out belong in the browser.
	document.addEventListener('click', (event) => {
		const link = (event.target as Element).closest?.('a[target="_blank"]');
		if (link instanceof HTMLAnchorElement && link.protocol.startsWith('http')) {
			event.preventDefault();
			openUrl(link.href);
		}
	});
}

function randomHex(): string {
	const bytes = crypto.getRandomValues(new Uint8Array(32));
	return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

async function sha256Hex(text: string): Promise<string> {
	const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
	return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
}

const isAndroid = () => navigator.userAgent.includes('Android');

// Signing in again under a name replaces that device, so names should tell devices apart.
async function deviceName(): Promise<string> {
	if (!isAndroid()) return (await import('@tauri-apps/api/core')).invoke('device_name');
	return navigator.userAgent.match(/Android [\d.]+; ([^;)]+?) Build/)?.[1] ?? 'Android';
}

let stopWaiting: (() => void) | undefined;

// Where the browser brings the login's code back to, and the code once it has.
async function codeReturn(): Promise<{ returnTo: string; code: Promise<string> }> {
	stopWaiting?.();
	if (isAndroid()) {
		const code = new Promise<string>((resolve) => {
			const received = (event: Event) => resolve((event as CustomEvent<string>).detail);
			addEventListener('login-code', received, { once: true });
			stopWaiting = () => removeEventListener('login-code', received);
		});
		return { returnTo: `${import.meta.env.VITE_LOGIN_SCHEME ?? 'citadel'}://login`, code };
	}
	const { invoke } = await import('@tauri-apps/api/core');
	const { listen } = await import('@tauri-apps/api/event');
	const port = await invoke<number>('listen_for_login');
	const code = new Promise<string>((resolve) => {
		listen<string>('login-code', (event) => resolve(event.payload)).then(
			(stop) => (stopWaiting = stop)
		);
	});
	return { returnTo: `http://127.0.0.1:${port}/callback`, code };
}

// Waits for the login in the system browser. Answers why it failed, if it did.
export async function signInThroughBrowser(): Promise<string | undefined> {
	const { openUrl } = await import('@tauri-apps/plugin-opener');
	const { postApiLoginsToken } = await import('#lib/api/generated/client.ts');

	const verifier = randomHex();
	const { returnTo, code } = await codeReturn();
	const query = new URLSearchParams({
		device: await deviceName(),
		challenge: await sha256Hex(verifier),
		returnTo
	});
	await openUrl(`${server}/connect-app?${query}`);

	const outcome = ok(await postApiLoginsToken({ code: await code, verifier }));
	if (outcome.outcome === 'refused') return outcome.reason;
	localStorage.setItem(tokenKey, outcome.token);
	return undefined;
}
