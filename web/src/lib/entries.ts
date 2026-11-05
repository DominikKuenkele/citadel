import type { EntryOutcome, LibraryEntry } from '#lib/api/generated/model/index.ts';

// The entry after a change, or undefined once the paper left the library; a refusal is shown.
export function afterChange(outcome: EntryOutcome, before: LibraryEntry | undefined) {
	switch (outcome.outcome) {
		case 'changed':
			return outcome.entry;
		case 'left':
			return undefined;
		case 'refused':
			alert(outcome.reason);
			return before;
	}
}
