import { error } from '@sveltejs/kit';
import { showToast } from '#lib/ui/toast.svelte.ts';

type Answer = { status: number; data: unknown };
type Success<R> = Extract<R, { status: 200 }> extends { data: infer Data } ? Data : never;

export function ok<R extends Answer>(response: R): Success<R> {
	if (response.status !== 200) {
		showToast('Citadel could not do that; try again.');
		throw new Error(`Request failed with ${response.status}`);
	}
	return response.data as Success<R>;
}

export function loaded<R extends Answer>(response: R): Success<R> {
	if (response.status !== 200) error(response.status, 'This could not be loaded.');
	return response.data as Success<R>;
}
