import { isApp } from '#lib/app.ts';
import type { Library } from './types.ts';

// The apps keep the library on the device, the web asks the server. Only what is used gets loaded:
// the web has no use for the apps' sync, nor the apps for most of the calls to the server.
export const library: Library = isApp
	? (await import('./local/device.ts')).device
	: (await import('./api.ts')).api;
