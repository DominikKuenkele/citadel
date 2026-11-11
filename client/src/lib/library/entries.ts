import type { EntryOutcome, LibraryEntry } from '#lib/api/generated/model/index.ts';
import { showToast } from '#lib/ui/toast.svelte.ts';

export function afterChange(outcome: EntryOutcome, before: LibraryEntry | undefined) {
	switch (outcome.outcome) {
		case 'changed':
			return outcome.entry;
		case 'left':
			return undefined;
		case 'refused':
			showToast(outcome.reason);
			return before;
	}
}

export async function optimistically(
	before: LibraryEntry | undefined,
	next: { [Field in keyof LibraryEntry]?: LibraryEntry[Field] | undefined },
	show: (entry: LibraryEntry | undefined) => void,
	change: () => Promise<EntryOutcome>
): Promise<void> {
	show({ starred: false, groups: [], hasPdf: false, ...before, ...next } as LibraryEntry);
	try {
		show(afterChange(await change(), before));
	} catch (error) {
		show(before);
		throw error;
	}
}
