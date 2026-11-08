<script lang="ts">
	import { invalidateAll } from '$app/navigation';
	import { getApiBibtex, postApiImport } from '#lib/api/generated/client.ts';
	import type { GroupItem, ImportOutcome } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Menu from '#lib/components/Menu.svelte';
	import { library } from '#lib/library/library.ts';
	import { apiParams, type Filters } from '#lib/papers.ts';
	import { menuItemClass, smallButtonClass } from '#lib/ui/styles.ts';
	import { showToast } from '#lib/ui/toast.svelte.ts';

	let {
		filters,
		group,
		notice = $bindable()
	}: {
		filters: Filters;
		// The open one, which imports go into.
		group: GroupItem | undefined;
		notice: string;
	} = $props();

	let open = $state(false);
	let importing = $state(false);
	let fileInput: HTMLInputElement | undefined = $state();

	async function copy() {
		open = false;
		// The server exports, so it has to know what the list shows.
		await library.refresh();
		const text = ok(await getApiBibtex(apiParams(filters, 'library')));
		await navigator.clipboard.writeText(text);
		notice = 'BibTeX copied.';
		setTimeout(() => (notice = ''), 1500);
	}

	type Done = Extract<ImportOutcome, { outcome: 'done' }>;

	function imported({ matched, created, withoutIdentifier, unreadable }: Done) {
		const entries = matched + created;
		return (
			`Imported ${entries} ${entries === 1 ? 'entry' : 'entries'}: ${matched} already in Citadel, ${created} new` +
			(withoutIdentifier
				? ` (${withoutIdentifier} without an Anthology id, arXiv id or DOI)`
				: '') +
			'.' +
			(unreadable.length
				? ` ${unreadable.length} ${unreadable.length === 1 ? "entry couldn't" : "entries couldn't"} be read.`
				: '')
		);
	}

	async function importBibtex(bibtex: string) {
		if (importing) return;
		importing = true;
		notice = 'Importing…';
		try {
			// A group made here only has its real id once the server knows it.
			await library.refresh();
			const outcome = ok(await postApiImport({ bibtex, group: filters.group }));
			if (outcome.outcome === 'refused') {
				notice = '';
				showToast(outcome.reason);
				return;
			}
			notice = imported(outcome);
			await library.refresh();
			await invalidateAll();
		} catch (error) {
			notice = '';
			throw error;
		} finally {
			importing = false;
		}
	}

	async function importFile(file: File | undefined) {
		if (file) await importBibtex(await file.text());
		if (fileInput) fileInput.value = '';
	}

	// Pasting BibTeX anywhere but a text field imports it, into the open group if there is one.
	function onpaste(event: ClipboardEvent) {
		const target = event.target as HTMLElement | null;
		if (target?.closest('input, textarea, [contenteditable]')) return;
		const text = event.clipboardData?.getData('text/plain') ?? '';
		if (!/@\w+\s*\{/.test(text)) return;
		event.preventDefault();
		importBibtex(text);
	}
</script>

<svelte:document {onpaste} />

<Menu title="BibTeX" place="md:right-0 md:mt-1 md:w-56 md:p-1" class="relative ml-auto" bind:open>
	{#snippet trigger()}
		<button
			type="button"
			title="BibTeX"
			aria-label="BibTeX"
			aria-expanded={open}
			class={smallButtonClass}
			onclick={() => (open = !open)}>⋯</button
		>
	{/snippet}
	<button
		type="button"
		class={menuItemClass}
		disabled={importing}
		onclick={() => {
			open = false;
			fileInput?.click();
		}}>Import from a file…</button
	>
	<button type="button" class={menuItemClass} onclick={copy}>Copy this list</button>
	<p class="px-2 py-1.5 text-xs text-muted max-md:hidden">
		Or paste BibTeX anywhere{group ? ` to add it to ${group.name}` : ''}.
	</p>
</Menu>
<input
	bind:this={fileInput}
	type="file"
	accept=".bib,text/x-bibtex,text/plain"
	class="hidden"
	onchange={(e) => importFile(e.currentTarget.files?.[0])}
/>
