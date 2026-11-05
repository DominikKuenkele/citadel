<script lang="ts">
	import { goto } from '$app/navigation';
	import { resolve } from '$app/paths';
	import FilterBar from '#lib/components/FilterBar.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Pagination from '#lib/components/Pagination.svelte';
	import PaperListItem from '#lib/components/PaperListItem.svelte';
	import TopicChips from '#lib/components/TopicChips.svelte';
	import { filtersToQuery, type Filters } from '#lib/papers.ts';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();

	const href = (filters: Filters) => resolve('/') + filtersToQuery(filters);
	const pages = $derived(Math.max(1, Math.ceil(data.papers.total / data.papers.pageSize)));
</script>

<PageHeader
	title="Papers"
	description="Browse and rank papers by topic fit, recency and citations. Every card shows how its score is made up."
/>

<section class="mt-4 space-y-4">
	<TopicChips
		topics={data.topics}
		active={data.filters.topic}
		href={(topic) =>
			href({
				...data.filters,
				topic,
				min: topic === undefined ? undefined : data.filters.min,
				page: undefined
			})}
	/>
	<FilterBar
		filters={data.filters}
		withPeriod={true}
		onchange={(next, options) =>
			goto(href(next), { reset: false, replace: options?.replace ?? false })}
	/>
	<div>
		<p class="mb-3 text-xs text-slate-500 dark:text-slate-400">
			{data.papers.total}
			{data.papers.total === 1 ? 'paper' : 'papers'}
		</p>
		{#each data.papers.papers as paper (paper.paperId)}
			<PaperListItem
				{paper}
				compact={data.filters.view === 'compact'}
				inLibrary={false}
				topicId={data.filters.topic}
				topics={data.topics}
				groups={data.groups}
			/>
		{:else}
			<div class="p-8 text-center text-slate-500 sm:p-16 dark:text-slate-400">
				No papers match these filters.
			</div>
		{/each}
		<Pagination
			page={data.filters.page ?? 1}
			{pages}
			href={(page) => href({ ...data.filters, page })}
		/>
	</div>
</section>
