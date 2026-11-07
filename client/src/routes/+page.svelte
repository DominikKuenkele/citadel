<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import FilterBar from '#lib/components/FilterBar.svelte';
	import PaperFeed from '#lib/components/PaperFeed.svelte';
	import PaperListItem from '#lib/components/PaperListItem.svelte';
	import TopicChips from '#lib/components/TopicChips.svelte';
	import { getApiPapers, getApiVenues } from '#lib/api/generated/client.ts';
	import { loaded, ok } from '#lib/api/ok.ts';
	import { apiParams, filtersToQuery, type Filters } from '#lib/papers.ts';
	import { reloading, shownFilters } from '#lib/pending.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const filters = $derived(shownFilters());

	const href = (filters: Filters) => resolve('/') + filtersToQuery(filters);
	const loadPage = async (page: number) =>
		ok(await getApiPapers({ ...apiParams(data.filters), page }));
</script>

<svelte:head><title>Papers · Citadel</title></svelte:head>

<section class="space-y-4">
	<TopicChips
		topics={data.topics}
		active={filters.topic}
		href={(topic) =>
			href({
				...filters,
				topic,
				min: topic === undefined ? undefined : filters.min
			})}
	/>
	<FilterBar
		{filters}
		withPeriod={true}
		sortable={['total', 'topic', 'text', 'recency', 'citations', 'authors', 'venue']}
		suggestVenues={async (q) => loaded(await getApiVenues({ q }))}
		onchange={(next, options) =>
			goto(href(next), { reset: false, replace: options?.replace ?? false })}
	/>
	<div>
		<p class="mb-3 text-xs text-slate-500 dark:text-slate-400">
			{data.papers.total}
			{data.papers.total === 1 ? 'paper' : 'papers'}
		</p>
		<PaperFeed first={data.papers} {loadPage} dimmed={reloading()}>
			{#snippet paper(paper)}
				<PaperListItem
					{paper}
					compact={filters.view === 'compact'}
					seeding={{ topicId: filters.topic, topics: data.topics }}
					groups={data.groups}
				/>
			{/snippet}
			{#snippet empty()}
				<div class="p-8 text-center text-slate-500 dark:text-slate-400 sm:p-16">
					No papers match these filters.
				</div>
			{/snippet}
		</PaperFeed>
	</div>
</section>
