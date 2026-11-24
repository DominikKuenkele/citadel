<script lang="ts">
	import { goto, invalidate, invalidateAll } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { untrack } from 'svelte';
	import { MediaQuery } from 'svelte/reactivity';
	import BibtexMenu from '#lib/components/BibtexMenu.svelte';
	import FilterBar from '#lib/components/FilterBar.svelte';
	import GroupTree from '#lib/components/GroupTree.svelte';
	import PaperFeed from '#lib/components/PaperFeed.svelte';
	import PaperListItem from '#lib/components/PaperListItem.svelte';
	import Menu from '#lib/components/Menu.svelte';
	import { library } from '#lib/library/library.ts';
	import { filtersToQuery, type Filters } from '#lib/papers.ts';
	import { reloading, shownFilters } from '#lib/pending.ts';
	import { smallButtonClass } from '#lib/ui/styles.ts';
	import { showToast } from '#lib/ui/toast.svelte.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const filters = $derived(shownFilters());
	let groups = $derived(data.groups);

	const href = (filters: Filters) => resolve('/library') + filtersToQuery(filters);
	const navigate = (filters: Filters, replace = false) =>
		goto(href(filters), { reset: false, replace });

	// Only a mouse drags papers onto the tree; on narrow screens it is a sheet.
	const wide = new MediaQuery('min-width: 48rem');
	const groupView = $derived(filters.tree !== 'off');
	const compact = $derived(filters.view !== 'cards');
	const activeGroup = $derived(groups.find((g) => g.groupId === filters.group));
	const activeName = $derived(activeGroup?.path.join(' / ') ?? 'All papers');
	const loadPage = (page: number) => library.libraryPage(data.filters, page);
	const emptyText = $derived(
		filters.group !== undefined
			? 'No papers in this group.'
			: filters.shelf || filters.starred
				? 'No papers match these filters.'
				: 'Your library is empty. Bookmark, star or group papers to keep them here.'
	);

	// What is loaded, not `filters`, which are ahead of it during a navigation. A group can go on
	// another device, or stay in the address that was remembered.
	$effect(() => {
		const { group } = data.filters;
		if (group === undefined || !data.groupsLoaded) return;
		if (data.groups.some((g) => g.groupId === group)) return;
		showToast('That group no longer exists.');
		// Untracked, as the filters change the moment this navigation starts.
		untrack(() => navigate({ ...filters, group: undefined }, true));
	});

	let groupsOpen = $state(false);
	let notice = $state('');
</script>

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
		sortable={library.sorts}
		matchings={library.matchings}
		suggestVenues={library.venues}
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
				<Menu title="Groups" place="" class="min-w-0 md:hidden" bind:open={groupsOpen}>
					{#snippet trigger()}
						<button
							type="button"
							aria-expanded={groupsOpen}
							class="{smallButtonClass} max-w-full"
							onclick={() => (groupsOpen = !groupsOpen)}
						>
							<span class="truncate">{activeName}</span>
							<span aria-hidden="true">▾</span>
						</button>
					{/snippet}
					{@render tree(true)}
				</Menu>
				{#if !groupView}
					<a
						href={href({ ...filters, tree: undefined, view: undefined })}
						class="{smallButtonClass} max-md:hidden"
					>
						<span aria-hidden="true">»</span> Groups
					</a>
					{#if activeGroup}
						<a
							href={href({ ...filters, group: undefined })}
							class="rounded-full bg-blue-100 px-3 py-1 text-xs font-medium text-blue-800 hover:bg-blue-200 max-md:hidden dark:bg-blue-950 dark:text-blue-200"
						>
							{activeName} <span aria-label="Show all groups">×</span>
						</a>
					{/if}
				{/if}
				<p class="shrink-0 text-xs text-muted">
					{data.papers.total}
					{data.papers.total === 1 ? 'paper' : 'papers'}
				</p>
				<BibtexMenu {filters} group={activeGroup} bind:notice />
			</div>
			<PaperFeed first={data.papers} {loadPage} dimmed={reloading()}>
				{#snippet paper(paper)}
					<PaperListItem
						{paper}
						{compact}
						grabbable={wide.current && groupView}
						{groups}
						ongroupschange={() => invalidate('app:groups')}
					/>
				{/snippet}
				{#snippet empty()}
					<div class="p-8 text-center text-muted sm:p-16">{emptyText}</div>
				{/snippet}
			</PaperFeed>
		</div>
	</div>
</section>
