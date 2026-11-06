<script lang="ts">
	import { goto, invalidateAll } from '$app/navigation';
	import { resolve } from '$app/paths';
	import {
		getApiBibtex,
		getApiGroups,
		getApiPapers,
		postApiImport
	} from '#lib/api/generated/client.ts';
	import { ok } from '#lib/api/ok.ts';
	import FilterBar from '#lib/components/FilterBar.svelte';
	import GroupTree from '#lib/components/GroupTree.svelte';
	import PaperFeed from '#lib/components/PaperFeed.svelte';
	import PaperListItem from '#lib/components/PaperListItem.svelte';
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/dismissible.ts';
	import { apiParams, filtersToQuery, type Filters } from '#lib/papers.ts';
	import { reloading, shownFilters } from '#lib/pending.svelte.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const filters = $derived(shownFilters());
	let groups = $derived(data.groups);

	const href = (filters: Filters) => resolve('/library') + filtersToQuery(filters);
	const navigate = (filters: Filters, replace = false) =>
		goto(href(filters), { reset: false, replace });

	// Only a mouse drags papers onto the tree; on narrow screens it is a sheet.
	const wide = matchMedia('(min-width: 48rem)').matches;
	const groupView = $derived(filters.tree !== 'off');
	const compact = $derived(filters.view !== 'cards');
	const activeGroup = $derived(groups.find((g) => g.groupId === filters.group));
	const activeName = $derived(activeGroup?.path.join(' / ') ?? 'All papers');
	const loadPage = async (page: number) =>
		ok(await getApiPapers({ ...apiParams(data.filters, 'library'), page }));
	const emptyText = $derived(
		filters.group !== undefined
			? 'No papers in this group.'
			: filters.shelf || filters.starred
				? 'No papers match these filters.'
				: 'Your library is empty. Bookmark, star or group papers to keep them here.'
	);

	let groupsOpen = $state(false);
	let actionsOpen = $state(false);
	let notice = $state('');
	let importing = $state(false);
	let fileInput: HTMLInputElement | undefined = $state();

	async function copyBibtex() {
		actionsOpen = false;
		const text = ok(await getApiBibtex(apiParams(filters, 'library')));
		await navigator.clipboard.writeText(text);
		notice = 'BibTeX copied.';
		setTimeout(() => (notice = ''), 1500);
	}

	const refreshGroups = async () => {
		groups = (await getApiGroups()).data;
	};

	async function importBibtex(bibtex: string) {
		if (importing) return;
		importing = true;
		notice = 'Importing…';
		const outcome = await postApiImport({ bibtex, group: filters.group })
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

	const small =
		'inline-flex items-center gap-1 rounded-md border border-slate-300 bg-white px-2 py-1 text-xs font-medium max-md:px-3.5 max-md:py-2.5 max-md:text-sm text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800';
	const action =
		'block w-full rounded px-2 py-1.5 text-left text-xs text-slate-700 hover:bg-slate-100 disabled:opacity-50 max-md:py-3 max-md:text-sm dark:text-slate-200 dark:hover:bg-slate-800';
</script>

<svelte:document {onpaste} />

<svelte:head><title>Library · Citadel</title></svelte:head>

{#snippet tree(sheet: boolean)}
	<GroupTree
		{groups}
		active={filters.group}
		href={(group) => href({ ...filters, group })}
		{...sheet ? {} : { hideHref: href({ ...filters, tree: 'off' }) }}
		onpick={() => (groupsOpen = false)}
		onchange={(changed) => {
			groups = changed;
			const gone = !changed.some((g) => g.groupId === filters.group);
			if (filters.group !== undefined && gone) navigate({ ...filters, group: undefined }, true);
			else invalidateAll();
		}}
	/>
{/snippet}

<section class="space-y-4">
	{#if notice}
		<p
			role="status"
			class="rounded-md bg-blue-50 px-3 py-2 text-sm text-blue-800 dark:bg-blue-950 dark:text-blue-200"
		>
			{notice}
		</p>
	{/if}
	<FilterBar
		{filters}
		withPeriod={false}
		withStatus
		defaultView="compact"
		onchange={(next, options) => navigate(next, options?.replace)}
	/>
	<div class={groupView ? 'gap-4 md:grid md:grid-cols-[16rem_1fr]' : undefined}>
		{#if groupView}
			<aside class="max-md:hidden md:sticky md:top-4 md:self-start">
				{@render tree(false)}
			</aside>
		{/if}
		<div class="min-w-0">
			<div class="mb-3 flex items-center gap-3">
				<div class="min-w-0 md:hidden" {@attach dismissible(() => (groupsOpen = false))}>
					<button
						type="button"
						aria-expanded={groupsOpen}
						class="{small} max-w-full"
						onclick={() => (groupsOpen = !groupsOpen)}
					>
						<span class="truncate">{activeName}</span>
						<span aria-hidden="true">▾</span>
					</button>
					{#if groupsOpen}
						<Popover title="Groups" place="" onclose={() => (groupsOpen = false)}>
							{@render tree(true)}
						</Popover>
					{/if}
				</div>
				{#if !groupView}
					<a
						href={href({ ...filters, tree: undefined, view: undefined })}
						class="{small} max-md:hidden"><span aria-hidden="true">»</span> Groups</a
					>
					{#if activeGroup}
						<a
							href={href({ ...filters, group: undefined })}
							class="rounded-full bg-blue-100 px-3 py-1 text-xs font-medium text-blue-800 hover:bg-blue-200 max-md:hidden dark:bg-blue-950 dark:text-blue-200"
							>{activeName} <span aria-label="Show all groups">×</span></a
						>
					{/if}
				{/if}
				<p class="shrink-0 text-xs text-slate-500 dark:text-slate-400">
					{data.papers.total}
					{data.papers.total === 1 ? 'paper' : 'papers'}
				</p>
				<div class="relative ml-auto" {@attach dismissible(() => (actionsOpen = false))}>
					<button
						type="button"
						title="BibTeX"
						aria-label="BibTeX"
						aria-expanded={actionsOpen}
						class={small}
						onclick={() => (actionsOpen = !actionsOpen)}>⋯</button
					>
					{#if actionsOpen}
						<Popover
							title="BibTeX"
							place="md:right-0 md:mt-1 md:w-56 md:p-1"
							onclose={() => (actionsOpen = false)}
						>
							<button
								type="button"
								class={action}
								disabled={importing}
								onclick={() => {
									actionsOpen = false;
									fileInput?.click();
								}}>Import from a file…</button
							>
							<button type="button" class={action} onclick={copyBibtex}>Copy this list</button>
							<p class="px-2 py-1.5 text-xs text-slate-500 max-md:hidden dark:text-slate-400">
								Or paste BibTeX anywhere{activeGroup ? ` to add it to ${activeGroup.name}` : ''}.
							</p>
						</Popover>
					{/if}
					<input
						bind:this={fileInput}
						type="file"
						accept=".bib,text/x-bibtex,text/plain"
						class="hidden"
						onchange={(e) => importFile(e.currentTarget.files?.[0])}
					/>
				</div>
			</div>
			<PaperFeed first={data.papers} {loadPage} dimmed={reloading()}>
				{#snippet paper(paper)}
					<PaperListItem
						{paper}
						{compact}
						grabbable={wide && groupView}
						topicId={filters.topic}
						topics={data.topics}
						{groups}
						ongroupschange={refreshGroups}
					/>
				{/snippet}
				{#snippet empty()}
					<div class="p-8 text-center text-slate-500 sm:p-16 dark:text-slate-400">{emptyText}</div>
				{/snippet}
			</PaperFeed>
		</div>
	</div>
</section>
