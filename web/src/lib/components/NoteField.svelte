<script lang="ts">
	import { putApiPapersPaperIdNote } from '#lib/api/generated/client.ts';
	import type { LibraryEntry } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';

	let { paperId, entry = $bindable() }: { paperId: number; entry: LibraryEntry | undefined } =
		$props();

	let text = $state(entry?.note ?? '');
	let saved = $state(false);
	let timer: ReturnType<typeof setTimeout> | undefined;

	function typed() {
		saved = false;
		clearTimeout(timer);
		timer = setTimeout(async () => {
			entry = ok(await putApiPapersPaperIdNote(paperId, { note: text })).entry;
			saved = true;
		}, 800);
	}
</script>

<div class="mt-2.5">
	<textarea
		bind:value={text}
		oninput={typed}
		rows="2"
		placeholder="Notes"
		aria-label="Notes"
		class="w-full rounded-md border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-slate-100"
	></textarea>
	{#if saved}<span class="text-xs text-slate-500 dark:text-slate-400">Saved</span>{/if}
</div>
