import { getApiStatus } from '#lib/api/generated/client.ts';
import { loaded } from '#lib/api/ok.ts';
import { isApp, Unreachable } from '#lib/app.ts';
import type { PageLoad } from './$types';

// In the apps the page also shows the device, which needs no connection.
export const load: PageLoad = async () => {
	try {
		return { status: loaded(await getApiStatus()) };
	} catch (error) {
		if (isApp && error instanceof Unreachable) return { status: undefined };
		throw error;
	}
};
