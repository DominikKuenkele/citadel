<script lang="ts">
	import { goto, invalidateAll } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { getApiBibtex, postApiImport } from '#lib/api/generated/client.ts';
	import { ok } from '#lib/api/ok.ts';
	import FilterBar from '#lib/components/FilterBar.svelte';
	import GroupTree from '#lib/components/GroupTree.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Pagination from '#lib/components/Pagination.svelte';
	import PaperListItem from '#lib/components/PaperListItem.svelte';
	import { apiParams, filtersToQuery, type Filters } from '#lib/papers.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	type Shelf = typeof data.shelf;
	const shelves: [Shelf, string, string][] = [
		['library', 'All', 'Your library is empty. Bookmark, star or group papers to keep them here.'],
		['reading-list', 'Reading list', 'Nothing on your reading list.'],
		['read', 'Read', 'No papers marked as read.'],
		['starred', 'Starred', 'No starred papers.']
	];
	const shelfPath = (shelf: Shelf) =>
		resolve('/library/[[shelf=shelf]]', { shelf: shelf === 'library' ? undefined : shelf });
	const href = (filters: Filters, shelf: Shelf = data.shelf) =>
		shelfPath(shelf) + filtersToQuery(filters);
	const navigate = (filters: Filters, replace = false) =>
		goto(href(filters), { reset: false, replace });

	const groupView = $derived(data.filters.tree !== 'off');
	const compact = $derived(data.filters.view !== 'cards');
	const activeGroup = $derived(data.groups.find((g) => g.groupId === data.filters.group));
	const pages = $derived(Math.max(1, Math.ceil(data.papers.total / data.papers.pageSize)));
	const empty = $derived(
		data.filters.group !== undefined
			? 'No papers in this group.'
			: (shelves.find(([s]) => s === data.shelf)?.[2] ?? '')
	);

	let notice = $state('');
	let importing = $state(false);
	let copied = $state(false);
	let fileInput: HTMLInputElement | undefined = $state();

	async function copyBibtex() {
		const { page: _page, ...filters } = apiParams(data.filters, data.shelf);
		const text = ok(await getApiBibtex(filters));
		await navigator.clipboard.writeText(text);
		copied = true;
		setTimeout(() => (copied = false), 1500);
	}

	async function importBibtex(bibtex: string) {
		if (importing) return;
		importing = true;
		notice = 'Importing…';
		const outcome = await postApiImport({ bibtex, group: data.filters.group })
			.then(ok)
			.finally(() => (importing = false));
		if (outcome.outcome === 'refused') {
			notice = '';
			alert(outcome.reason);
			return;
		}
		const { matched, created, withoutIdentifier, unreadable } = outcome;
		const entries = matched + created;
		notice =
			`Imported ${entries} ${entries === 1 ? 'entry' : 'entries'}: ${matched} already in Citadel, ${created} new` +
			(withoutIdentifier
				? ` (${withoutIdentifier} without an Anthology id, arXiv id or DOI)`
				: '') +
			'.' +
			(unreadable.length
				? ` ${unreadable.length} ${unreadable.length === 1 ? "entry couldn't" : "entries couldn't"} be read.`
				: '');
		await invalidateAll();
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

	const button =
		'rounded-md border border-slate-300 bg-white px-3 py-1.5 text-sm font-medium text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800';
</script>

<svelte:document {onpaste} />

<PageHeader
	title="Library"
	description="The papers you keep: your reading list, what you've read, starred papers and your groups."
/>

<section class="mt-4 space-y-4">
	<div class="flex flex-wrap items-center justify-between gap-2">
		<nav class="flex flex-wrap gap-1" aria-label="Shelves">
			{#each shelves as [shelf, label] (shelf)}
				<a
					href={href({ ...data.filters, page: undefined }, shelf)}
					aria-current={shelf === data.shelf ? 'page' : undefined}
					class={[
						'rounded-md px-3 py-1.5 text-sm font-medium transition-colors',
						shelf === data.shelf
							? 'bg-blue-600 text-white'
							: 'text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800'
					]}>{label}</a
				>
			{/each}
		</nav>
		<div class="flex flex-wrap gap-2">
			<button
				type="button"
				class={[button, 'disabled:opacity-50']}
				disabled={importing}
				onclick={() => fileInput?.click()}>Import BibTeX</button
			>
			<input
				bind:this={fileInput}
				type="file"
				accept=".bib,text/x-bibtex,text/plain"
				class="hidden"
				onchange={(e) => importFile(e.currentTarget.files?.[0])}
			/>
			<button type="button" class={button} onclick={copyBibtex}>
				{copied ? 'Copied' : 'Copy BibTeX'}
			</button>
		</div>
	</div>
	{#if notice}
		<p
			role="status"
			class="rounded-md bg-blue-50 px-3 py-2 text-sm text-blue-800 dark:bg-blue-950 dark:text-blue-200"
		>
			{notice}
		</p>
	{/if}
	<FilterBar
		filters={data.filters}
		withPeriod={false}
		defaultView="compact"
		onchange={(next, options) => navigate(next, options?.replace)}
	/>
	{#if !groupView && activeGroup}
		<a
			href={href({ ...data.filters, group: undefined, page: undefined })}
			class="inline-flex items-center gap-1 rounded-full bg-blue-100 px-3 py-1 text-xs font-medium text-blue-800 hover:bg-blue-200 dark:bg-blue-950 dark:text-blue-200"
			>Group: {activeGroup.path} <span aria-label="Show all groups">×</span></a
		>
	{/if}
	<div class={groupView ? 'grid gap-4 md:grid-cols-[16rem_1fr]' : undefined}>
		{#if groupView}
			<aside class="md:sticky md:top-4 md:self-start">
				<GroupTree
					groups={data.groups}
					active={data.filters.group}
					href={(group) => href({ ...data.filters, group, page: undefined })}
					hideHref={href({ ...data.filters, tree: 'off', page: undefined })}
					onchange={(groups) => {
						const gone = !groups.some((g) => g.groupId === data.filters.group);
						if (data.filters.group !== undefined && gone)
							navigate({ ...data.filters, group: undefined, page: undefined }, true);
						else invalidateAll();
					}}
				/>
			</aside>
		{/if}
		<div class="min-w-0">
			<div class="mb-3 flex items-center gap-3">
				{#if !groupView}
					<a
						href={href({ ...data.filters, tree: undefined, view: undefined, page: undefined })}
						class="inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2 py-1 text-xs font-medium text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
						><span aria-hidden="true">»</span> Groups</a
					>
				{/if}
				<p class="text-xs text-slate-500 dark:text-slate-400">
					{data.papers.total}
					{data.papers.total === 1 ? 'paper' : 'papers'}{#if data.filters.group !== undefined}
						· paste BibTeX to import it into this group{/if}
				</p>
			</div>
			{#each data.papers.papers as paper (paper.paperId)}
				<PaperListItem
					{paper}
					{compact}
					grabbable={groupView}
					topicId={data.filters.topic}
					topics={data.topics}
					groups={data.groups}
				/>
			{:else}
				<div class="p-8 text-center text-slate-500 sm:p-16 dark:text-slate-400">{empty}</div>
			{/each}
			<Pagination
				page={data.filters.page ?? 1}
				{pages}
				href={(page) => href({ ...data.filters, page })}
			/>
		</div>
	</div>
</section>
