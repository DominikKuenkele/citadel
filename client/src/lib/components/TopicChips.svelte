<script lang="ts">
	import type { TopicItem } from '#lib/api/generated/model/index.ts';

	let {
		topics,
		active,
		href
	}: { topics: TopicItem[]; active: number | undefined; href: (topic?: number) => string } =
		$props();
</script>

{#snippet chip(on: boolean, target: string, label: string)}
	<a
		href={target}
		class={[
			'shrink-0 rounded-full border px-3 py-1.5 text-xs font-medium transition-colors',
			on
				? 'border-blue-600 bg-blue-600 text-white shadow-sm'
				: 'border-slate-200 bg-surface text-body hover:border-slate-300 hover:bg-raised dark:border-slate-700'
		]}
	>
		{label}
	</a>
{/snippet}

<div class="-mx-1 flex gap-2 overflow-x-auto px-1 pb-1 sm:flex-wrap sm:overflow-visible">
	{@render chip(active === undefined, href(), 'All topics')}
	{#each topics as topic (topic.topicId)}
		{@render chip(active === topic.topicId, href(topic.topicId), topic.name)}
	{/each}
</div>
