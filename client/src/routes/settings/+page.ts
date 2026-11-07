import {
	getApiSettingsTiers,
	getApiSettingsVenues,
	getApiSettingsWeights,
	getApiTokens
} from '#lib/api/generated/client.ts';
import { loaded } from '#lib/api/ok.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async () => {
	const [weights, tiers, venues, tokens] = await Promise.all([
		getApiSettingsWeights(),
		getApiSettingsTiers(),
		getApiSettingsVenues(),
		getApiTokens()
	]);
	return {
		weights: loaded(weights),
		tiers: loaded(tiers),
		venues: loaded(venues),
		tokens: loaded(tokens)
	};
};
