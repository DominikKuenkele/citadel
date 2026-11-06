import { error } from '@sveltejs/kit';
import {
	getApiSettingsTiers,
	getApiSettingsVenues,
	getApiSettingsWeights,
	getApiTokens
} from '#lib/api/generated/client.ts';
import type { PageLoad } from './$types';

export const load: PageLoad = async () => {
	const [weights, tiers, venues, tokens] = await Promise.all([
		getApiSettingsWeights(),
		getApiSettingsTiers(),
		getApiSettingsVenues(),
		getApiTokens()
	]);
	if (tiers.status !== 200) error(tiers.status, 'The venue tiers could not be loaded.');
	return { weights: weights.data, tiers: tiers.data, venues: venues.data, tokens: tokens.data };
};
