import { error } from '@sveltejs/kit';
import { showToast } from '#lib/ui/toast.svelte.ts';

type Answer = { status: number; data: unknown };
type Success<R> = Extract<R, { status: 200 }> extends { data: infer Data } ? Data : never;

// The answer's data if it succeeded; anything else is a bug or an outage, not an outcome.
export function ok<R extends Answer>(response: R): Success<R> {
	if (response.status !== 200) {
		showToast('Citadel could not do that; try again.');
		throw new Error(`Request failed with ${response.status}`);
	}
	return response.data as Success<R>;
}

// The same for what a page loads, which then shows the error page.
export function loaded<R extends Answer>(response: R): Success<R> {
	if (response.status !== 200) error(response.status, 'This could not be loaded.');
	return response.data as Success<R>;
}
