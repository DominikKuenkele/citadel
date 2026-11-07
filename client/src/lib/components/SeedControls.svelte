<script lang="ts">
	import {
		deleteApiTopicsTopicIdPapersPaperIdSeed,
		putApiTopicsTopicIdPapersPaperIdSeed
	} from '#lib/api/generated/client.ts';
	import type { Polarity, TopicItem } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Select from '#lib/components/Select.svelte';
	import { showToast } from '#lib/ui/toast.svelte.ts';

	let {
		paperId,
		topicId,
		topics,
		seed = $bindable()
	}: {
		paperId: number;
		topicId: number | undefined;
		topics: TopicItem[];
		seed: Polarity | undefined;
	} = $props();

	let seededAs: string | undefined = $state();

	async function toggle(polarity: Polarity) {
		if (topicId === undefined) return;
		const before = seed;
		seed = before === polarity ? undefined : polarity;
		try {
			if (before === polarity) {
				seed = ok(await deleteApiTopicsTopicIdPapersPaperIdSeed(topicId, paperId)).seed;
				return;
			}
			const r = ok(await putApiTopicsTopicIdPapersPaperIdSeed(topicId, paperId, { polarity }));
			if (r.outcome === 'changed') {
				seed = r.seed;
			} else {
				seed = before;
				showToast(r.reason);
			}
		} catch (error) {
			seed = before;
			throw error;
		}
	}

	// Without a topic open, a paper can still be made a positive seed of any topic.
	async function seedOf(topic: TopicItem) {
		const r = ok(
			await putApiTopicsTopicIdPapersPaperIdSeed(topic.topicId, paperId, { polarity: 'positive' })
		);
		if (r.outcome === 'changed') seededAs = topic.name;
		else showToast(r.reason);
	}

	const on =
		'border-blue-200 bg-blue-50 text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300';
	const off =
		'border-slate-300 dark:border-slate-700 bg-white dark:bg-slate-900 text-slate-500 dark:text-slate-400 hover:bg-slate-50 dark:hover:bg-slate-800';
</script>

{#if topicId !== undefined}
	<span class="inline-flex flex-wrap gap-2">
		{#each [['positive', 'More like this'], ['negative', 'Less like this']] as const as [polarity, label] (polarity)}
			<button
				type="button"
				onclick={() => toggle(polarity)}
				aria-pressed={seed === polarity}
				class={[
					'rounded border px-2.5 py-1 text-xs max-md:px-3.5 max-md:py-2.5 max-md:text-sm',
					seed === polarity ? on : off
				]}>{seed === polarity ? `✓ ${label}` : label}</button
			>
		{/each}
	</span>
{:else if seededAs}
	<span class="inline-block rounded border px-2.5 py-1 text-xs {on}">✓ Seed of {seededAs}</span>
{:else if topics.length > 0}
	<Select
		value=""
		placeholder="Seed of topic…"
		label="Make this a seed of a topic"
		align="left"
		boxed
		options={topics.map((topic): [string, string] => [String(topic.topicId), topic.name])}
		onchange={(topicId) => {
			const topic = topics.find((t) => String(t.topicId) === topicId);
			if (topic) seedOf(topic);
		}}
	/>
{/if}
