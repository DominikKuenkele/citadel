<script lang="ts">
	import {
		deleteApiPapersPaperIdPdf,
		getApiPapersPaperIdBibtex,
		getGetApiPapersPaperIdPdfUrl,
		postApiPapersPaperIdPdfImport,
		putApiPapersPaperIdPdf,
		putApiPapersPaperIdStar,
		putApiPapersPaperIdStatus
	} from '#lib/api/generated/client.ts';
	import type { LibraryEntry, ReadStatus } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/dismissible.ts';
	import { afterChange, optimistically } from '#lib/entries.ts';

	let {
		paperId,
		sourcePdf,
		entry = $bindable()
	}: { paperId: number; sourcePdf: string | undefined; entry: LibraryEntry | undefined } = $props();

	let menuOpen = $state(false);
	let copied = $state(false);
	const pdfUrl = $derived(getGetApiPapersPaperIdPdfUrl(paperId));

	const show = (next: LibraryEntry | undefined) => (entry = next);

	async function setStar() {
		const starred = !entry?.starred;
		await optimistically(entry, { starred }, show, async () => {
			return ok(await putApiPapersPaperIdStar(paperId, { starred })).entry;
		});
	}

	async function setStatus(status: ReadStatus) {
		const next = entry?.status === status ? undefined : status;
		await optimistically(entry, { status: next }, show, async () => {
			return ok(await putApiPapersPaperIdStatus(paperId, { status: next })).entry;
		});
	}

	async function importPdf() {
		menuOpen = false;
		entry = afterChange(ok(await postApiPapersPaperIdPdfImport(paperId)), entry);
	}

	async function uploadPdf(file: File | undefined) {
		menuOpen = false;
		if (file) entry = afterChange(ok(await putApiPapersPaperIdPdf(paperId, file)), entry);
	}

	async function removePdf() {
		menuOpen = false;
		if (confirm('Remove the stored PDF?'))
			entry = ok(await deleteApiPapersPaperIdPdf(paperId)).entry;
	}

	async function copyBibtex() {
		const r = await getApiPapersPaperIdBibtex(paperId);
		if (r.status !== 200) return;
		await navigator.clipboard.writeText(r.data);
		copied = true;
		setTimeout(() => (copied = false), 1200);
	}

	const off =
		'border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800';
	const item =
		'block w-full rounded px-2 py-1.5 text-left text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800 max-md:py-3 max-md:text-sm';
</script>

{#snippet toggle(
	on: boolean,
	label: string,
	onClass: string,
	act: () => void,
	path: string,
	stroke: string
)}
	<button
		type="button"
		onclick={act}
		title={label}
		aria-label={label}
		aria-pressed={on}
		class={['h-8 w-8 rounded-md border leading-none max-sm:h-10 max-sm:w-10', on ? onClass : off]}
	>
		<svg
			viewBox="0 0 20 20"
			class="mx-auto h-4 w-4"
			fill={on && stroke !== 'check' ? 'currentColor' : 'none'}
			stroke="currentColor"
			stroke-width={stroke === 'check' ? (on ? 2.4 : 1.8) : 1.8}
			stroke-linecap="round"
			stroke-linejoin="round"
			aria-hidden="true"><path d={path} /></svg
		>
	</button>
{/snippet}

<span class="flex gap-1.5 max-sm:gap-2.5">
	<div class="relative" {@attach dismissible(() => (menuOpen = false))}>
		<!-- With a PDF, a click opens it and the menu is a right-click (a long press) away. -->
		<button
			type="button"
			onclick={() =>
				entry?.hasPdf ? window.open(pdfUrl, '_blank', 'noopener') : (menuOpen = !menuOpen)}
			oncontextmenu={(e) => {
				e.preventDefault();
				menuOpen = !menuOpen;
			}}
			title={entry?.hasPdf ? 'Open the PDF; right-click for more' : 'Add a PDF'}
			aria-label={entry?.hasPdf ? 'PDF' : 'Add a PDF'}
			aria-expanded={menuOpen}
			class={[
				'flex h-8 items-center rounded-md border px-2 text-xs font-medium max-sm:h-10 max-sm:px-3',
				entry?.hasPdf
					? 'border-rose-300 bg-rose-50 text-rose-700 dark:border-rose-700 dark:bg-rose-950 dark:text-rose-300'
					: off
			]}>PDF</button
		>
		{#if menuOpen}
			<Popover
				title="PDF"
				place="md:right-0 md:mt-1 md:w-56 md:p-1 md:text-xs"
				onclose={() => (menuOpen = false)}
			>
				{#if entry?.hasPdf}<a href={pdfUrl} target="_blank" rel="noopener" class={item}>Open</a
					>{/if}
				{#if sourcePdf}
					<a
						href={sourcePdf}
						target="_blank"
						rel="noopener noreferrer"
						onclick={() => (menuOpen = false)}
						class={item}>Open at the source</a
					>
				{/if}
				<button type="button" onclick={importPdf} class={item}
					>{entry?.hasPdf
						? 'Import again from the source'
						: 'Import from the Anthology or arXiv'}</button
				>
				<label class="{item} cursor-pointer">
					{entry?.hasPdf ? 'Replace with a file…' : 'Upload a file…'}
					<input
						type="file"
						accept="application/pdf"
						class="sr-only"
						onchange={(e) => uploadPdf(e.currentTarget.files?.[0])}
					/>
				</label>
				{#if entry?.hasPdf}
					<button type="button" onclick={removePdf} class="{item} text-red-600 dark:text-red-400"
						>Remove</button
					>
				{/if}
			</Popover>
		{/if}
	</div>
	{@render toggle(
		entry?.starred ?? false,
		entry?.starred ? 'Unstar' : 'Star: worth keeping',
		'border-amber-300 bg-amber-50 text-amber-600 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-300',
		setStar,
		'M10 2.2l2.4 4.9 5.4.8-3.9 3.8.9 5.4-4.8-2.6-4.8 2.6.9-5.4-3.9-3.8 5.4-.8z',
		'star'
	)}
	{@render toggle(
		entry?.status === 'toRead',
		entry?.status === 'toRead' ? 'Take off the reading list' : 'Put on the reading list',
		'border-blue-300 bg-blue-50 text-blue-700 dark:border-blue-700 dark:bg-blue-950 dark:text-blue-300',
		() => setStatus('toRead'),
		'M5 2.5h10v15l-5-3-5 3v-15z',
		'bookmark'
	)}
	{@render toggle(
		entry?.status === 'haveRead',
		entry?.status === 'haveRead' ? 'Mark as not read' : 'Mark as read',
		'border-emerald-300 bg-emerald-50 text-emerald-700 dark:border-emerald-700 dark:bg-emerald-950 dark:text-emerald-300',
		() => setStatus('haveRead'),
		'M4 10.5l4 4 8-9',
		'check'
	)}
	{#if entry}
		<button
			type="button"
			onclick={copyBibtex}
			title="Copy the BibTeX entry"
			aria-label="Copy the BibTeX entry"
			class={[
				'h-8 w-8 rounded-md border font-mono text-xs leading-none max-sm:h-10 max-sm:w-10',
				copied ? 'border-emerald-300 text-emerald-600' : off
			]}>{'{}'}</button
		>
	{/if}
</span>
